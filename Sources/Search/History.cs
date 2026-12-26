namespace Search.Core;

public static class History
{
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
        return history.Where(visit => Address.IsBookmark(visit.Url))
            .OrderByDescending(visit => visit.At).DistinctBy(visit => Identity(visit.Url))
            .Take(8).Where(visit => !open.Contains(Identity(visit.Url))).Take(3);
    }

    public static IEnumerable<Tab> TabOffers(string typed, IEnumerable<Tab> tabs, Tab? active)
    {
        var whole = typed.Trim();
        if (whole.Length == 0) return [];
        var words = whole.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        var ranked = tabs.Where(tab => tab != active && tab.Url != Address.Blank &&
            tab.Private == (active?.Private == true) && !Address.IsInternal(tab.Url))
            .Select(tab => (Tab: tab, Score: Relevance(tab, whole, words)))
            .Where(item => item.Score > 0).OrderByDescending(item => item.Score)
            .ThenByDescending(item => item.Tab.LastUsed).Select(item => item.Tab).ToList();
        return ranked.Where(tab => !tab.IsPin).Take(3).Concat(ranked.Where(tab => tab.IsPin).Take(2));
    }

    private static int Relevance(Tab tab, string whole, string[] words)
    {
        var address = Address.Pretty(tab.Url);
        if (tab.Label.StartsWith(whole, StringComparison.OrdinalIgnoreCase) ||
            address.StartsWith(whole, StringComparison.OrdinalIgnoreCase)) return 3;
        var text = tab.Label + " " + address;
        if (words.All(word => Fuzzy.StartsWord(word, text))) return 2;
        return whole.Length >= 2 && words.All(word => text.Contains(word, StringComparison.OrdinalIgnoreCase)) ? 1 : 0;
    }

    public static IEnumerable<(string Label, string Url)> Places(Library library, string typed, bool afterHistory)
    {
        var query = typed.Trim();
        if (query.Length == 0) return [];
        var terms = Fuzzy.Words(query);
        var bookmarks = library.Bookmarks.Select(item => (Label: item.Title, item.Url));
        var visits = library.History.Select(item => (Label: item.Title, item.Url));
        var kept = Direct(bookmarks);
        var visited = Direct(visits);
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
            foreach (var item in visits.Take(3000).Concat(bookmarks))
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
}
