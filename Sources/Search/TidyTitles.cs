using System.Buffers;
using System.Globalization;
using System.Text;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("tabs.tidy")]
    public bool TidiesTitles { get; set; }
}

public sealed partial class Tab
{
    public sealed record Tidied(string Of, string Text, bool Quiet, string Host);

    [JsonIgnore] public Tidied? Tidy { get; internal set; }
    [JsonIgnore] public bool TidyTitlePopup { get; set; }
    [JsonIgnore] public string? WornTitle => TidyTitles.Worn(this);
    [JsonIgnore] public string? GlintTitle => Tidy is { Quiet: false } ? WornTitle : null;
    [JsonIgnore] public string OwnTitle => TidyTitles.OwnTitle(this);
}

public sealed class TidyTitles
{
    public const int ShortEnough = 24;
    public const int Longest = 48;
    private const int CacheSize = 400;
    private const string ShortTitle = "Short title:";
    private static readonly char[] Newlines = ['\n', '\r', '\v', '\f', '\u0085', '\u2028', '\u2029'];
    private static readonly string[] Separators = [" | ", " · ", " — ", " – ", " - ", " • ", " » "];
    private static readonly string[] GenericHeadings = ["home", "welcome", "homepage", "start page"];

    private readonly object gate = new();
    private readonly Dictionary<Guid, CancellationTokenSource> settling = [];
    private readonly List<WeakReference<Tab>> waiting = [];
    private readonly Dictionary<(string Host, string Title), string> made = [];
    private readonly Queue<(string Host, string Title)> order = [];
    private readonly Func<string, string, CancellationToken, Task<string?>> shorten;
    private readonly TimeSpan delay;
    private readonly Action<Tab>? changed;
    private readonly Func<Tab, bool> sleeping;
    private readonly Func<Action, Task> onOwner;
    private CancellationTokenSource? worker;
    private Job? active;
    private bool enabled;

    public TidyTitles(Func<string, string, CancellationToken, Task<string?>>? shorten = null, TimeSpan? settle = null,
        Action<Tab>? changed = null, Func<Tab, bool>? sleeping = null, Func<Action, Task>? onOwner = null)
    {
        this.shorten = shorten ?? ((title, place, _) => Task.FromResult<string?>(ShortenAt(title, place)));
        delay = settle ?? TimeSpan.FromSeconds(1);
        this.changed = changed;
        this.sleeping = sleeping ?? (tab => tab.PutDown || tab.Waiting);
        this.onOwner = onOwner ?? (action => { action(); return Task.CompletedTask; });
    }

    public static bool Available => true;

    public bool Enabled
    {
        get { lock (gate) return enabled; }
    }

    public void Turned(bool on, IEnumerable<Tab> tabs)
    {
        lock (gate)
        {
            enabled = on;
            if (!on) Forget(tabs);
            else foreach (var tab in tabs) Saw(tab);
        }
    }

    public void Saw(Tab tab)
    {
        lock (gate)
        {
            if (!enabled || !Wanted(tab)) return;
            CancelSettling(tab.Id);
            var key = Key(tab);
            if (made.TryGetValue(key, out var answer))
            {
                Wear(tab, key, answer);
                return;
            }
            if (active is { Closed: false } job && job.Key == key && SameTab(job.Tab, tab)) return;
            var pending = new CancellationTokenSource();
            settling[tab.Id] = pending;
            _ = Settle(tab.Id, new(tab), pending);
        }
    }

    public void Closed(Tab tab)
    {
        lock (gate)
        {
            CancelSettling(tab.Id);
            waiting.RemoveAll(entry => !entry.TryGetTarget(out var target) || target == tab);
            if (active is { } job && SameTab(job.Tab, tab)) job.Closed = true;
        }
    }

    public void Forget(IEnumerable<Tab> tabs)
    {
        lock (gate)
        {
            var pending = settling.Values.ToArray();
            settling.Clear();
            foreach (var item in pending) item.Cancel();
            var running = worker;
            worker = null;
            active = null;
            running?.Cancel();
            waiting.Clear();
            made.Clear();
            order.Clear();
            foreach (var tab in tabs)
            {
                if (tab.Tidy is null) continue;
                tab.Tidy = null;
                changed?.Invoke(tab);
            }
        }
    }

    private void CancelSettling(Guid id)
    {
        if (settling.Remove(id, out var pending)) pending.Cancel();
    }

    private async Task Settle(Guid id, WeakReference<Tab> reference, CancellationTokenSource pending)
    {
        try
        {
            await Task.Delay(delay, pending.Token).ConfigureAwait(false);
            await onOwner(() =>
            {
                lock (gate)
                {
                    if (pending.IsCancellationRequested || !reference.TryGetTarget(out var tab)) return;
                    settling.Remove(id);
                    if (!waiting.Any(item => SameTab(item, tab))) waiting.Add(reference);
                    if (worker is not null) return;
                    worker = new CancellationTokenSource();
                    _ = Work(worker);
                }
            }).ConfigureAwait(false);
        }
        catch (OperationCanceledException) { }
        finally
        {
            lock (gate)
            {
                if (settling.GetValueOrDefault(id) == pending) settling.Remove(id);
                pending.Dispose();
            }
        }
    }

    private async Task Work(CancellationTokenSource running)
    {
        try
        {
            while (!running.IsCancellationRequested)
            {
                Job? job = null;
                await onOwner(() =>
                {
                    lock (gate)
                    {
                        if (worker == running) job = Take();
                        if (job is null && worker == running) worker = null;
                    }
                }).ConfigureAwait(false);
                if (job is null) return;

                var answer = await Ask(job, running.Token).ConfigureAwait(false);
                await onOwner(() =>
                {
                    lock (gate)
                    {
                        if (worker != running) return;
                        active = null;
                        if (answer is null || job.Closed || !job.Tab.TryGetTarget(out var tab) || tab.Private) return;
                        if (made.TryAdd(job.Key, answer))
                        {
                            order.Enqueue(job.Key);
                            if (order.Count > CacheSize) made.Remove(order.Dequeue());
                        }
                        if (Wanted(tab) && Key(tab) == job.Key) Wear(tab, job.Key, answer);
                    }
                }).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) { }
        finally
        {
            lock (gate)
            {
                if (worker == running)
                {
                    active = null;
                    worker = null;
                }
                running.Dispose();
            }
        }
    }

    private Job? Take()
    {
        while (waiting.Count != 0)
        {
            var next = waiting[0];
            waiting.RemoveAt(0);
            if (!enabled || !next.TryGetTarget(out var tab) || !Wanted(tab)) continue;
            var key = Key(tab);
            if (made.TryGetValue(key, out var answer))
            {
                Wear(tab, key, answer);
                continue;
            }
            return active = new(next, key, tab.Title!, Place(AddressOf(tab)));
        }
        return null;
    }

    private async Task<string?> Ask(Job job, CancellationToken token)
    {
        try
        {
            token.ThrowIfCancellationRequested();
            var answer = await shorten(job.Title, job.Place, token).WaitAsync(token).ConfigureAwait(false);
            return answer is null ? null : Clean(answer, job.Title);
        }
        catch (Exception) { return null; }
    }

    private void Wear(Tab tab, (string Host, string Title) key, string answer)
    {
        if (tab.Tidy is null && answer.Length == 0) return;
        if (tab.Tidy is { } old && old.Of == key.Title && old.Text == answer && old.Host == key.Host) return;
        tab.Tidy = answer.Length == 0 ? null : new(key.Title, answer, sleeping(tab), key.Host);
        changed?.Invoke(tab);
    }

    private static bool SameTab(WeakReference<Tab> reference, Tab tab) =>
        reference.TryGetTarget(out var target) && target == tab;

    private sealed record Job(WeakReference<Tab> Tab, (string Host, string Title) Key, string Title, string Place)
    {
        public bool Closed { get; set; }
    }

    private static bool Wanted(Tab tab) =>
        !tab.Private && string.IsNullOrEmpty(tab.Name) && tab.Url != Address.Blank &&
        !Address.IsInternal(tab.Url) && PinnedTitle(tab) is null && PopupHost(tab) is null &&
        tab.Title is { } title && Count(Plain(title)) > ShortEnough;

    private static Uri? AddressOf(Tab tab) => Uri.TryCreate(tab.Url, UriKind.Absolute, out var uri) ? uri : null;
    private static string Host(Uri? address) => address is { IsAbsoluteUri: true } ? address.IdnHost : "";
    private static (string Host, string Title) Key(Tab tab) => (Host(AddressOf(tab)), Plain(tab.Title ?? ""));
    private static string? PinnedTitle(Tab tab) =>
        tab.IsPin && !PinIconHome.Away(tab) && tab.PinTitle is { Length: > 0 } title ? title : null;

    private static string? PopupHost(Tab tab)
    {
        if (!tab.TidyTitlePopup || Host(AddressOf(tab)) is not { Length: > 0 } host) return null;
        return host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;
    }

    internal static string? Worn(Tab tab)
    {
        if (tab.Private || tab.Tidy is not { } tidy || Address.IsInternal(tab.Url)) return null;
        var key = Key(tab);
        return tidy.Of == key.Title && tidy.Host == key.Host ? tidy.Text : null;
    }

    public static string Label(Tab tab) =>
        Named(tab) ?? PinnedTitle(tab) ?? PopupHost(tab) ?? tab.WornTitle ?? PageTitle(tab);

    public static string OwnTitle(Tab tab) => Named(tab) ?? PinnedTitle(tab) ?? PageTitle(tab);

    private static string? Named(Tab tab) => tab.Name is { Length: > 0 } name ? name : null;
    private static string PageTitle(Tab tab) => tab.Title is { Length: > 0 } title ? title :
        tab.Url == Address.Blank ? "New Tab" : Address.Display(tab.Url);

    public static int Relevance(Tab tab, string whole, IReadOnlyList<string> words, bool fuzzy = false)
    {
        var label = Label(tab);
        var raw = Named(tab) is null && tab.Title != label ? tab.Title : null;
        var address = Address.Pretty(tab.Url);
        if (label.StartsWith(whole, StringComparison.OrdinalIgnoreCase) ||
            raw?.StartsWith(whole, StringComparison.OrdinalIgnoreCase) == true ||
            address.StartsWith(whole, StringComparison.OrdinalIgnoreCase)) return 3;
        var text = label + " " + raw + " " + address;
        if (words.All(word => Fuzzy.StartsWord(word, text))) return 2;
        if (Count(whole) >= 2 && words.All(word => text.Contains(word, StringComparison.OrdinalIgnoreCase))) return 1;
        return fuzzy && Fuzzy.Rank(words, text) >= 0 ? 1 : 0;
    }

    public static string? MarkdownLink(Tab tab)
    {
        if (tab.Url == Address.Blank || Address.IsInternal(tab.Url) || AddressOf(tab) is not { } url) return null;
        var title = tab.OwnTitle.Replace("\\", "\\\\").Replace("[", "\\[").Replace("]", "\\]");
        return $"[{title}]({Address.WithoutCredentials(url).AbsoluteUri})";
    }

    public static string Plain(string title)
    {
        var rest = title.AsSpan();
        while (true)
        {
            rest = rest.TrimStart();
            if (rest.IsEmpty) return title;
            if (rest[0] is '•' or '●' or '*')
            {
                rest = rest[1..];
                continue;
            }
            var close = rest[0] switch { '(' => ')', '[' => ']', _ => '\0' };
            if (close == '\0') break;
            var end = rest.IndexOf(close);
            if (end < 2 || !IsCount(rest[1..end])) break;
            rest = rest[(end + 1)..];
        }
        return rest.ToString();
    }

    private static bool IsCount(ReadOnlySpan<char> text)
    {
        while (!text.IsEmpty)
        {
            if (Rune.DecodeFromUtf16(text, out var rune, out var length) != OperationStatus.Done ||
                !(Rune.IsNumber(rune) || rune.Value is ',' or '.' or '+')) return false;
            text = text[length..];
        }
        return true;
    }

    public static string Place(Uri? address)
    {
        if (address is not { IsAbsoluteUri: true, Scheme: "http" or "https" } || address.IdnHost.Length == 0) return "";
        var original = address.OriginalString.AsSpan();
        var schemeEnd = original.IndexOf("://", StringComparison.Ordinal);
        if (schemeEnd < 0) return address.IdnHost;
        var rest = original[(schemeEnd + 3)..];
        var end = rest.IndexOfAny('/', '?', '#');
        if (end < 0 || rest[end] != '/') return address.IdnHost;
        var path = address.GetComponents(UriComponents.Path | UriComponents.KeepDelimiter, UriFormat.SafeUnescaped);
        return address.IdnHost + Prefix(path, 80);
    }

    public static string Clean(string answer, string title)
    {
        var text = answer.Split(Newlines, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "";
        if (text.StartsWith(ShortTitle, StringComparison.Ordinal)) text = text[ShortTitle.Length..];
        text = text.AsSpan().Trim(" \t\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u202f\u205f\u3000\"'“”‘’«»*")
            .TrimEnd(".。").Trim().ToString();
        if (Count(text) > Longest)
        {
            var cut = Prefix(text, Longest);
            var space = cut.LastIndexOf(' ');
            text = (space < 0 ? cut : cut[..space]) + "…";
        }
        return Count(text) * 4L <= Count(title) * 3L ? text : "";
    }

    public static string Shorten(string title, Uri? address) => Clean(ShortenAt(title, Place(address)), title);

    private static string ShortenAt(string title, string place)
    {
        var text = Prefix(string.Join(' ', Plain(title).Split(Newlines, StringSplitOptions.RemoveEmptyEntries)), 300);
        if (Uri.TryCreate(text, UriKind.Absolute, out var titleUrl) && titleUrl.Scheme is "http" or "https" or "file")
            return "";
        var parts = text.Split(Separators, StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length == 0) return "";
        var host = place.Split('/', 2)[0];
        var site = host.Split('.').FirstOrDefault(part => !part.Equals("www", StringComparison.OrdinalIgnoreCase));
        var subject = parts.FirstOrDefault(part => !GenericHeadings.Contains(part, StringComparer.OrdinalIgnoreCase) &&
            !part.Equals(site, StringComparison.OrdinalIgnoreCase) &&
            !(parts.Length > 1 && part.StartsWith("Pull Request #", StringComparison.OrdinalIgnoreCase))) ?? parts[0];
        var words = subject.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        return string.Join(' ', words.Take(5)).TrimEnd(':', ',', ';', '-', '–', '—');
    }

    private static int Count(string text) => new StringInfo(text).LengthInTextElements;
    private static string Prefix(string text, int length)
    {
        var info = new StringInfo(text);
        return info.LengthInTextElements <= length ? text : info.SubstringByTextElements(0, length);
    }
}
