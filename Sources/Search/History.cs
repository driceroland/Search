using System.Text;
using System.Text.Json.Serialization;
using PlacesHistory = Search.Core.History;

namespace Search.Core;

public static partial class History
{

    public static Uri? Kept(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var page) && page.Scheme is "http" or "https" &&
        page.Host.Length > 0 ? Address.WithoutCredentials(page) : null;

    private static double Weight(Visit visit, DateTimeOffset now) =>
        Math.Clamp(visit.Count, 0, MostVisits) * Math.Exp(-Math.Max(0, (now - visit.At).TotalDays) / 30);

    internal static List<Visit> ForDisk(List<Visit> visits)
    {
        if (visits.Count <= Cap) return visits;
        var now = DateTimeOffset.UtcNow;
        return visits.OrderByDescending(item => Weight(item, now)).Take(Cap).ToList();
    }

    internal static void Prune(List<Visit> visits)
    {
        if (visits.Count <= Cap + Slack) return;
        var now = DateTimeOffset.UtcNow;
        var important = visits.OrderByDescending(item => item.At).Take(Slack).Select(item => item.Key)
            .Concat(visits.OrderByDescending(item => Weight(item, now)).Select(item => item.Key))
            .Distinct(StringComparer.Ordinal).Take(Cap).ToHashSet(StringComparer.Ordinal);
        visits.RemoveAll(item => !important.Contains(item.Key));
    }

    public static IEnumerable<Visit> Everything(IEnumerable<Visit> visits, string filter = "")
    {
        var needle = filter.Trim();
        return visits.Where(item => Kept(item.Url) is { } link &&
            (item.Title.Length > 0 || link.AbsolutePath != "/") &&
            (needle.Length == 0 || item.Title.Contains(needle, StringComparison.OrdinalIgnoreCase) ||
                Stripped(Address.Editable(link)).Contains(needle, StringComparison.OrdinalIgnoreCase)))
            .OrderByDescending(item => item.At).DistinctBy(item => item.Key);
    }

    public static Dictionary<string, int> Visits(IEnumerable<Visit> visits, IEnumerable<string> sites)
    {
        var counts = sites.Distinct(StringComparer.Ordinal).ToDictionary(key => key, _ => 0, StringComparer.Ordinal);
        var wanted = counts.Keys.Select(key =>
        {
            var bare = Stripped(key);
            var slash = bare.IndexOf('/');
            return (Key: key, Host: slash < 0 ? bare : bare[..slash], Path: slash < 0 ? "" : bare[slash..]);
        }).ToArray();
        foreach (var item in visits)
        {
            if (Kept(item.Url) is not { } link) continue;
            var host = Stripped(link.IdnHost);
            foreach (var site in wanted)
            {
                if (site.Path.Length == 0)
                {
                    if (host != site.Host && !host.EndsWith("." + site.Host, StringComparison.Ordinal)) continue;
                }
                else if (host != site.Host || !link.AbsolutePath.Equals(site.Path, StringComparison.OrdinalIgnoreCase) &&
                    !link.AbsolutePath.StartsWith(site.Path + "/", StringComparison.OrdinalIgnoreCase)) continue;
                counts[site.Key] = Math.Min(MostVisits, counts[site.Key] + Math.Clamp(item.Count, 0, MostVisits));
            }
        }
        return counts;
    }

    private static string Stripped(string text)
    {
        text = text.Trim().ToLowerInvariant();
        if (text.StartsWith("https://", StringComparison.Ordinal)) text = text[8..];
        else if (text.StartsWith("http://", StringComparison.Ordinal)) text = text[7..];
        return text.StartsWith("www.", StringComparison.Ordinal) ? text[4..] : text;
    }

    public sealed record Ending(string Suffix, string Url);

    public static Ending? Completion(string typed, IEnumerable<(string Url, bool Bookmark)> places)
    {
        if (typed.Length == 0 || typed.Trim() != typed) return null;
        var single = typed.Length == 1;
        foreach (var place in places.OrderBy(item => item.Bookmark).Take(single ? 1 : 3))
        {
            if (single && place.Bookmark) return null;
            if (!Uri.TryCreate(place.Url, UriKind.Absolute, out var url) || url.Scheme is not ("https" or "http")) continue;
            var link = new UriBuilder(Address.WithoutCredentials(url)) { Fragment = "" };
            var key = Address.Editable(link.Uri);
            if (single && key.IndexOfAny(['/', '?', '#']) >= 0) continue;
            if (key.StartsWith("www.", StringComparison.OrdinalIgnoreCase) &&
                !key.StartsWith(typed, StringComparison.OrdinalIgnoreCase) &&
                link.Host.StartsWith("www.", StringComparison.OrdinalIgnoreCase))
            {
                link.Host = link.Host[4..];
                key = key[4..];
            }
            if (!key.StartsWith(typed, StringComparison.OrdinalIgnoreCase)) continue;
            var rest = key[typed.Length..];
            if (!Address.TryNavigate(typed + rest, out var actual) ||
                Identity(actual.AbsoluteUri) != Identity(link.Uri.AbsoluteUri)) continue;
            return rest.Length == 0 ? null : new Ending(rest, Address.WithoutCredentials(url).AbsoluteUri);
        }
        return null;
    }

    // Fragments and trailing slashes identify positions on the same saved page.
    public static string Identity(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var link) || link.Scheme is not ("http" or "https")) return url;
        var page = Address.WithoutCredentials(link);
        return page.GetLeftPart(UriPartial.Path).TrimEnd('/') + page.Query;
    }

    public static IEnumerable<Visit> Recent(IEnumerable<Visit> history, IEnumerable<Tab> tabs, bool isPrivate)
    {
        if (isPrivate) return [];
        var open = tabs.Select(tab => Identity(tab.Url)).ToHashSet(StringComparer.Ordinal);
        return Everything(history).Take(8).Where(visit => !open.Contains(visit.Key)).Take(3);
    }

    public static IEnumerable<Tab> TabOffers(string typed, IEnumerable<Tab> tabs, Tab? active)
    {
        var whole = typed.Trim();
        if (whole.Length == 0) return [];
        var words = whole.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        var ranked = tabs.Where(tab => tab != active && tab.Url != Address.Blank &&
            tab.Private == (active?.Private == true) && !Address.IsInternal(tab.Url))
            .Select(tab => (Tab: tab, Score: TidyTitles.Relevance(tab, whole, words)))
            .Where(item => item.Score > 0).OrderByDescending(item => item.Score)
            .ThenByDescending(item => item.Tab.LastUsed).Select(item => item.Tab).ToList();
        return ranked.Where(tab => !tab.IsPin).Take(3).Concat(ranked.Where(tab => tab.IsPin).Take(2));
    }

    public static IEnumerable<(string Label, string Url)> Places(Library library, string typed, bool afterHistory,
        Library? visitLibrary = null)
    {
        var query = typed.Trim();
        if (query.Length == 0) return [];
        var terms = Fuzzy.Words(query);
        var bookmarks = library.Bookmarks.Select(item => (Label: item.Title, item.Url));
        var kept = Direct(bookmarks);
        var visited = (visitLibrary ?? library).HistorySuggestions(query);
        var places = new List<(string Label, string Url)>(3);
        var shown = new HashSet<string>(StringComparer.Ordinal);

        if (afterHistory)
        {
            var marked = kept.ToDictionary(item => Identity(item.Url));
            foreach (var item in visited.Take(2)) Add(marked.GetValueOrDefault(Identity(item.Url), item));
            foreach (var item in kept) Add(item);
            foreach (var item in visited.Skip(2)) Add(marked.GetValueOrDefault(Identity(item.Url), item));
        }
        else
        {
            var first = visited.Count == 0 ? null : Identity(visited[0].Url);
            foreach (var item in kept)
            {
                if (places.Count == 2 && first != null && !shown.Contains(first) && Identity(item.Url) != first) break;
                Add(item);
            }
            foreach (var item in visited) Add(item);
        }

        if (places.Count < 3 && query.Length <= 80)
        {
            foreach (var item in bookmarks)
            {
                if (Fuzzy.Rank(terms, item.Label + " " + item.Url) >= 0) Add(item);
                if (places.Count == 3) break;
            }
        }
        return places;

        List<(string Label, string Url)> Direct(IEnumerable<(string Label, string Url)> source) =>
            source.Where(item => item.Label.Contains(query, StringComparison.OrdinalIgnoreCase) ||
                item.Url.Contains(query, StringComparison.OrdinalIgnoreCase))
                .DistinctBy(item => Identity(item.Url))
                .OrderByDescending(item => Address.Display(item.Url).StartsWith(query, StringComparison.OrdinalIgnoreCase))
                .Take(3).ToList();

        void Add((string Label, string Url) item)
        {
            if (places.Count < 3 && shown.Add(Identity(item.Url))) places.Add(item);
        }
    }

    // Reuse the text of each visit across keystrokes, dropping the whole index
    // when the profile's history changes. The ordering is stable on score ties.
    internal sealed class SearchIndex
    {
        private sealed record Page(string Label, string Url, string Address, string Host, string Findable,
            int Length, double? Popularity);

        private readonly Visit[] snapshot;
        private readonly List<Page> pages = [];
        private readonly DateTimeOffset epoch;

        internal SearchIndex(IEnumerable<Visit> visits, DateTimeOffset at)
        {
            snapshot = visits.ToArray();
            epoch = at;
            var weights = new Dictionary<string, double>(StringComparer.Ordinal);
            var hosts = new HashSet<string>(StringComparer.Ordinal);
            var indexed = new List<(Visit Visit, string Address, string Index, string Own)>();
            foreach (var visit in snapshot)
            {
                if (Kept(visit.Url) is not { } link) continue;
                hosts.Add(Stripped(link.IdnHost));
                var address = Address.Editable(link.Fragment.Length == 0 ? link : new UriBuilder(link) { Fragment = "" }.Uri);
                var searchable = Stripped(address);
                var own = searchable.EndsWith('/') ? searchable[..^1] : searchable;
                indexed.Add((visit, address, searchable, own));
                weights.TryAdd(own, 0);
            }

            // Credit only prefixes that are pages in their own right. Paths with
            // thousands of separators must not allocate a string for each one.
            var lengths = weights.Keys.Select(key => key.Length).ToHashSet();
            foreach (var (visit, _, _, own) in indexed)
            {
                var weight = Weight(visit, epoch);
                weights[own] += weight;
                for (var n = 0; n < own.Length; n++)
                {
                    if (own[n] is not ('/' or '?' or '#')) continue;
                    if (lengths.Contains(n) && weights.TryGetValue(own[..n], out var value)) weights[own[..n]] = value + weight;
                    if (own[n] != '/') break;
                }
            }

            foreach (var (visit, address, searchable, own) in indexed)
            {
                var end = searchable.IndexOfAny(['/', '?', '#']);
                var host = end < 0 ? searchable : searchable[..end];
                var label = visit.Title.Length == 0 ? address : visit.Title;
                pages.Add(new(label, visit.Url, searchable, host, visit.Title.ToLowerInvariant() + " " + searchable,
                    Encoding.UTF8.GetByteCount(address), weights[own]));
            }
            foreach (var (host, title) in Known)
                if (!hosts.Contains(host))
                    pages.Add(new(title, "https://" + host + "/", host, host, title.ToLowerInvariant() + " " + host,
                        Encoding.UTF8.GetByteCount(host), null));
        }

        internal bool Current(List<Visit> visits)
        {
            if (visits.Count != snapshot.Length) return false;
            for (var i = 0; i < snapshot.Length; i++)
                if (!ReferenceEquals(snapshot[i], visits[i])) return false;
            return true;
        }

        internal List<(string Label, string Url)> Find(string typed, int limit, DateTimeOffset now)
        {
            var query = Stripped(typed);
            if (query.Length == 0 || limit <= 0) return [];
            var words = query.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            var canSearchText = Encoding.UTF8.GetByteCount(query) >= 3;
            var fade = Math.Exp(-Math.Max(0, (now - epoch).TotalDays) / 30);
            var best = new List<(Page Page, double Score)>();
            foreach (var page in pages)
            {
                if (page.Address.StartsWith(query, StringComparison.Ordinal)) Offer(page, 4);
                else if (Fuzzy.StartsWord(query, page.Host)) Offer(page, 3);
                else if (canSearchText && words.All(word => page.Findable.Contains(word, StringComparison.Ordinal)))
                    Offer(page, words.All(word => Fuzzy.StartsWord(word, page.Findable)) ? 2 : 1);
            }
            if (best.Count < limit && query.Length is >= 4 and <= 80)
                foreach (var page in pages)
                    if (Fuzzy.Match(words, page.Findable) == 0) Offer(page, 1);
            return best.Select(item => (item.Page.Label, item.Page.Url)).ToList();

            void Offer(Page page, int fit)
            {
                var score = fit * (page.Popularity is { } weight ? Math.Log(2 + weight * fade) : Math.Log(1.5));
                var index = best.FindIndex(other => score > other.Score ||
                    score == other.Score && page.Length < other.Page.Length);
                if (index < 0) index = best.Count;
                if (index >= limit) return;
                best.Insert(index, (page, score));
                if (best.Count > limit) best.RemoveAt(limit);
            }
        }
    }

    public static List<(string Label, string Url)> Suggestions(IEnumerable<Visit> visits, string typed,
        int limit = 5, DateTimeOffset? at = null)
    {
        var now = at ?? DateTimeOffset.UtcNow;
        return new SearchIndex(visits, now).Find(typed, limit, now);
    }
}

public sealed partial class Library
{
    public event Action? HistoryChanged;
    private PlacesHistory.SearchIndex? searchIndex;
    private readonly Dictionary<Guid, Library> spaceHistories = [];
    private bool spaceHistoriesSeeded;

    // Keep each space's visit index and notifications in memory, and only its visits on disk.
    // The presence of this property, including an empty map, marks the legacy history migration.
    [JsonPropertyName("SpaceHistory")]
    public Dictionary<Guid, List<Visit>> SavedSpaceHistory
    {
        get => spaceHistories.Where(item => item.Value.History.Count != 0)
            .ToDictionary(item => item.Key, item => item.Value.SavedHistory);
        set
        {
            spaceHistoriesSeeded = true;
            spaceHistories.Clear();
            if (value == null) return;
            foreach (var (space, visits) in value)
            {
                var history = HistoryFor(space);
                history.SavedHistory = visits;
                history.LoadHistory();
            }
        }
    }

    public Library HistoryFor(Guid? space)
    {
        if (space is not { } id) return this;
        if (!spaceHistories.TryGetValue(id, out var history)) spaceHistories[id] = history = new();
        return history;
    }

    public IEnumerable<Visit> HistoryAcrossSpaces() =>
        History.Concat(spaceHistories.Values.SelectMany(history => history.History));

    public void SeedSpaceHistories(IEnumerable<Guid> spaces)
    {
        if (spaceHistoriesSeeded) return;
        spaceHistoriesSeeded = true;
        foreach (var space in spaces) HistoryFor(space).ImportHistory(History);
    }

    public void ForgetSpaceHistory(Guid space)
    {
        if (spaceHistories.TryGetValue(space, out var history)) history.ForgetVisitsSince(null);
    }

    internal List<(string Label, string Url)> HistorySuggestions(string query)
    {
        var now = DateTimeOffset.UtcNow;
        if (searchIndex == null || !searchIndex.Current(History)) searchIndex = new(History, now);
        return searchIndex.Find(query, 3, now);
    }

    private void PublishHistory()
    {
        searchIndex = null;
        HistoryChanged?.Invoke();
    }

    public void Record(Tab tab, DateTimeOffset? at = null)
    {
        if (tab.Private || PlacesHistory.Kept(tab.Url) is not { } page) return;
        var now = at ?? DateTimeOffset.UtcNow;
        if (page.AbsolutePath != "/") Add(page.GetLeftPart(UriPartial.Authority) + "/", "", true);
        var title = tab.Title ?? "";
        if (title == tab.Url) title = page.AbsoluteUri;
        Add(page.AbsoluteUri, title, false);
        PlacesHistory.Prune(History);
        PublishHistory();

        void Add(string url, string name, bool credit)
        {
            var key = PlacesHistory.Identity(url);
            var existing = History.FindIndex(item => item.Key == key);
            var count = 1;
            if (existing >= 0)
            {
                var previous = History[existing];
                History.RemoveAt(existing);
                count = Math.Clamp(previous.Count, 0, PlacesHistory.MostVisits - 1) + 1;
                if (name.Length == 0) name = previous.Title;
                if (credit) url = previous.Url;
            }
            History.Insert(0, new(name, url, now, count));
        }
    }

    public void Retitle(string url, string title)
    {
        if (string.IsNullOrEmpty(title)) return;
        var key = PlacesHistory.Identity(url);
        var index = History.FindIndex(item => item.Key == key);
        if (index < 0 || History[index].Title == title) return;
        History[index] = History[index] with { Title = title };
        PublishHistory();
    }

    public void LoadHistory() => MergeHistory(History, loading: true);

    public int ImportHistory(IEnumerable<Visit> visits) => MergeHistory(visits, loading: false);

    private int MergeHistory(IEnumerable<Visit> visits, bool loading)
    {
        var pages = loading ? new Dictionary<string, Visit>(StringComparer.Ordinal) :
            History.DistinctBy(item => item.Key).ToDictionary(item => item.Key, StringComparer.Ordinal);
        var changes = new HashSet<string>(StringComparer.Ordinal);
        foreach (var raw in visits)
        {
            if (raw == null || PlacesHistory.Kept(raw.Url) is not { } page) continue;
            var title = raw.Title == raw.Url ? page.AbsoluteUri : raw.Title ?? "";
            var next = new Visit(title, page.AbsoluteUri, raw.At, Math.Clamp(raw.Count, 0, PlacesHistory.MostVisits));
            if (pages.TryGetValue(next.Key, out var previous))
            {
                var newest = next.At > previous.At;
                // Old local logs contain individual visits. Re-importing an export must be idempotent.
                var count = loading ? Math.Min(PlacesHistory.MostVisits, previous.Count + next.Count) :
                    Math.Max(previous.Count, next.Count);
                var useNewTitle = previous.Title.Length == 0 || loading && newest && next.Title.Length != 0;
                next = new Visit(useNewTitle ? next.Title : previous.Title, loading && newest ? next.Url : previous.Url,
                    newest ? next.At : previous.At, count);
                if (next == previous) continue;
            }
            pages[next.Key] = next;
            changes.Add(next.Key);
        }
        if (!loading && changes.Count == 0) return 0;
        if (loading) RehomeCredits(pages);
        History = pages.Values.OrderByDescending(item => item.At).ToList();
        PlacesHistory.Prune(History);
        PublishHistory();
        return changes.Count;
    }

    // Older stores credited HTTPS on the bare host for every deep page,
    // even when the visits were actually HTTP, www or a nonstandard port.
    private static void RehomeCredits(Dictionary<string, Visit> pages)
    {
        var homes = new Dictionary<string, Dictionary<string, long>>(StringComparer.Ordinal);
        foreach (var visit in pages.Values)
        {
            if (PlacesHistory.Kept(visit.Url) is not { } link || link.AbsolutePath == "/") continue;
            var host = link.IdnHost;
            if (host.StartsWith("www.", StringComparison.Ordinal)) host = host[4..];
            if (!homes.TryGetValue(host, out var origins)) homes[host] = origins = new(StringComparer.Ordinal);
            var key = link.GetLeftPart(UriPartial.Authority);
            origins[key] = origins.GetValueOrDefault(key) + visit.Count;
        }
        foreach (var entry in pages.Values.Where(item => item.Title.Length == 0).ToArray())
        {
            if (PlacesHistory.Kept(entry.Url) is not { Scheme: "https", IsDefaultPort: true, Query.Length: 0,
                    AbsolutePath: "/" } page || page.IdnHost.StartsWith("www.", StringComparison.Ordinal) ||
                !homes.TryGetValue(page.IdnHost, out var origins) || origins.ContainsKey(entry.Key)) continue;
            var destination = origins.OrderByDescending(pair => pair.Value).ThenBy(pair => pair.Key, StringComparer.Ordinal).First().Key;
            pages.Remove(entry.Key);
            if (pages.TryGetValue(destination, out var current))
                pages[destination] = current with
                {
                    At = current.At > entry.At ? current.At : entry.At,
                    Count = Math.Min(PlacesHistory.MostVisits, current.Count + entry.Count)
                };
            else pages[destination] = new Visit("", destination + "/", entry.At, entry.Count);
        }
    }

    public int ForgetHistory(IEnumerable<string> selected)
    {
        var keys = selected.ToHashSet(StringComparer.Ordinal);
        if (keys.Count == 0) return 0;
        var orphaned = new HashSet<string>(StringComparer.Ordinal);
        var stillUsed = new HashSet<string>(StringComparer.Ordinal);
        foreach (var item in History)
            if (PlacesHistory.Kept(item.Url) is { } page && page.AbsolutePath != "/")
                (keys.Contains(item.Key) ? orphaned : stillUsed).Add(page.GetLeftPart(UriPartial.Authority));
        orphaned.ExceptWith(stillUsed);
        return RemoveHistory(item => keys.Contains(item.Key) || item.Title.Length == 0 && orphaned.Contains(item.Key));
    }

    public int ForgetHistorySince(DateTimeOffset? cutoff)
    {
        ClearArchive(cutoff);
        var removed = ForgetVisitsSince(cutoff);
        foreach (var history in spaceHistories.Values.ToArray()) removed += history.ForgetVisitsSince(cutoff);
        return removed;
    }

    public int ForgetVisitsSince(DateTimeOffset? cutoff) =>
        RemoveHistory(item => cutoff == null || item.At >= cutoff.Value);

    private int RemoveHistory(Predicate<Visit> remove)
    {
        var count = History.RemoveAll(remove);
        if (count != 0) PublishHistory();
        return count;
    }
}
