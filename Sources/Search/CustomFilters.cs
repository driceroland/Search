using System.Net;
using System.Security.Cryptography;
using System.Text;

namespace Search.Core;

public static class CustomFilters
{
    public const int Limit = 50_000_000;
    private static readonly HttpClient Client = new(new HttpClientHandler
    {
        UseCookies = false, UseDefaultCredentials = false, AutomaticDecompression = DecompressionMethods.All
    }) { Timeout = TimeSpan.FromSeconds(30) };

    internal static async Task<string> Download(Uri url, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(60));
        using var response = await Client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        if (response.RequestMessage?.RequestUri?.Scheme != "https" || response.Content.Headers.ContentLength > Limit)
            throw new InvalidDataException("A subscription needs an HTTPS list under 50 MB.");
        await using var stream = await response.Content.ReadAsStreamAsync(limit.Token).ConfigureAwait(false);
        using var buffer = new MemoryStream();
        var chunk = new byte[32768];
        int length;
        while ((length = await stream.ReadAsync(chunk, limit.Token).ConfigureAwait(false)) > 0)
        {
            if (buffer.Length + length > Limit) throw new InvalidDataException("Filter list exceeds 50 MB.");
            buffer.Write(chunk, 0, length);
        }
        return new UTF8Encoding(false, true).GetString(buffer.GetBuffer(), 0, (int)buffer.Length).TrimStart('\ufeff');
    }

    public static Uri? SubscriptionUrl(string? address)
    {
        if (!Uri.TryCreate(address?.Trim(), UriKind.Absolute, out var url) || url.Scheme != "https" ||
            url.Host.Length == 0 || !string.IsNullOrEmpty(url.UserInfo) ||
            url.OriginalString.Split(new[] { "://" }, 2, StringSplitOptions.None).Last().Split('/', '?', '#')[0].Contains('@'))
            return null;
        return new UriBuilder(url) { Fragment = "", Port = url.IsDefaultPort ? -1 : url.Port }.Uri;
    }

    public static IEnumerable<string> NewSubscriptions(IEnumerable<string> candidates, IEnumerable<string> existing)
    {
        var seen = existing.Select(item => SubscriptionUrl(item)?.AbsoluteUri).OfType<string>().ToHashSet(StringComparer.Ordinal);
        foreach (var item in candidates)
            if (SubscriptionUrl(item) is { } url && seen.Add(url.AbsoluteUri)) yield return url.AbsoluteUri;
    }
}

public sealed class FilterService(string dataPath, Func<Uri, CancellationToken, Task<string>>? fetch = null) : IDisposable
{
    private readonly string cache = Path.Combine(dataPath, "FilterLists");
    private readonly Dictionary<string, DateTimeOffset> attempted = new();
    private readonly Dictionary<string, string> errors = new();
    private CancellationTokenSource? active;
    private string? previous;
    private string[] subscribed = [];
    public FilterRules Rules { get; private set; } = new();
    public IReadOnlyDictionary<string, string> Errors => errors;
    public bool Busy => active != null;
    public event Action? Changed;

    private string CacheFile(string list) => Path.Combine(cache,
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(list))) + ".txt");

    public async Task Update(Preferences prefs, bool force = false, bool scheduled = false, bool cacheOnly = false)
    {
        var lists = CustomFilters.NewSubscriptions(prefs.FilterSubscriptions, []).ToArray();
        var text = prefs.UsesCustomFilters ? prefs.CustomFilters : null;
        var same = previous == text && subscribed.SequenceEqual(lists);
        if (!force && same && (!scheduled || Busy)) return;
        active?.Cancel();
        active = null;
        foreach (var removed in subscribed.Except(lists))
        {
            errors.Remove(removed);
            attempted.Remove(removed);
            try { File.Delete(CacheFile(removed)); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
        }
        previous = text;
        subscribed = lists;
        if (text == null) { Rules = new(); Changed?.Invoke(); return; }
        using var request = new CancellationTokenSource();
        active = request;
        var token = request.Token;
        try
        {
            if (!same)
            {
                var cached = await Compile();
                token.ThrowIfCancellationRequested();
                Rules = cached;
                Changed?.Invoke();
            }
            if (cacheOnly) return;
            var downloaded = false;
            foreach (var list in lists)
            {
                token.ThrowIfCancellationRequested();
                var file = CacheFile(list);
                try
                {
                    if (!force && DateTimeOffset.UtcNow - attempted.GetValueOrDefault(list) < TimeSpan.FromDays(1)) continue;
                    if (!force && File.Exists(file) && DateTime.UtcNow - File.GetLastWriteTimeUtc(file) < TimeSpan.FromDays(1)) continue;
                    attempted[list] = DateTimeOffset.UtcNow;
                    Changed?.Invoke();
                    var contents = await (fetch ?? CustomFilters.Download)(new Uri(list), token);
                    token.ThrowIfCancellationRequested();
                    if (string.IsNullOrWhiteSpace(contents) || contents.AsSpan().TrimStart().StartsWith("<") ||
                        Encoding.UTF8.GetByteCount(contents) > CustomFilters.Limit)
                        throw new InvalidDataException("The response was not a supported filter list.");
                    Directory.CreateDirectory(cache);
                    var temp = file + "." + Guid.NewGuid().ToString("N") + ".tmp";
                    try
                    {
                        await File.WriteAllTextAsync(temp, contents, token);
                        token.ThrowIfCancellationRequested();
                        File.Move(temp, file, overwrite: true);
                    }
                    finally { File.Delete(temp); }
                    downloaded = true;
                    errors.Remove(list);
                }
                catch (Exception error) when (!token.IsCancellationRequested && error is HttpRequestException or
                    IOException or UnauthorizedAccessException or InvalidDataException or DecoderFallbackException or OperationCanceledException)
                {
                    errors[list] = error.Message;
                }
            }
            if (downloaded)
            {
                var fresh = await Compile();
                token.ThrowIfCancellationRequested();
                Rules = fresh;
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        finally
        {
            if (active == request) { active = null; Changed?.Invoke(); }
        }

        Task<FilterRules> Compile() => Task.Run(() => FilterRules.Compile(Inputs(), token), token);
        IEnumerable<string> Inputs()
        {
            yield return text;
            foreach (var list in lists)
            {
                token.ThrowIfCancellationRequested();
                var path = CacheFile(list);
                string? value = null;
                try
                {
                    if (File.Exists(path) && new FileInfo(path).Length <= CustomFilters.Limit) value = File.ReadAllText(path);
                }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
                if (value != null) yield return value;
            }
        }
    }

    public void Dispose() => active?.Cancel();
}
