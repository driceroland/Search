using System.Net;
using System.Text.RegularExpressions;

namespace Search.Core;

public record Bookmark(string Title, string Url, string Folder = "");
public record Visit(string Title, string Url, DateTimeOffset At);
public record SitePreferences
{
    public bool? BlockAds { get; set; }
    public bool? Darken { get; set; }
    public double? Zoom { get; set; }
    public string Css { get; set; } = "";
    public List<string> Hidden { get; set; } = [];
}

public sealed partial class Library
{
    public string? ProfileLabel { get; set; }
    public List<SpacesExport.Pin> SharedPins { get; set; } = [];
    public List<Bookmark> Bookmarks { get; set; } = [];
    public List<Visit> History { get; set; } = [];
    public List<Download> Downloads { get; set; } = [];
    public Dictionary<string, SitePreferences> Sites { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, string> SiteSearches { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    public List<SearchSite> LearnedSearches { get; set; } = [];

    public void KeepSearch(SearchSite site)
    {
        if (LearnedSearches.Any(item => item.Host == site.Host) ||
            SiteSearch.Adopt(site.Host, site.Template) is not { } verified) return;
        LearnedSearches.Add(verified);
        if (LearnedSearches.Count > SiteSearch.MaximumLearned)
            LearnedSearches.RemoveRange(0, LearnedSearches.Count - SiteSearch.MaximumLearned);
    }
    public Dictionary<string, string> ExtensionFolders { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, ExtensionEntry> ExtensionPages { get; set; } = new(StringComparer.Ordinal);
    public string[] ExtensionPinOrder { get; set; } = [];

    public string[] PinnedExtensionIds() => ExtensionPins.Ordered(
        ExtensionPages.Where(pair => pair.Value.Pinned).Select(pair => pair.Key).ToArray(), ExtensionPinOrder);

    public void PinExtension(string id, bool pin)
    {
        if (!ExtensionPages.TryGetValue(id, out var entry)) return;
        ExtensionPinOrder = ExtensionPins.Pinning(id, pin, PinnedExtensionIds());
        entry.Pinned = pin;
    }

    public void ForgetExtension(string id)
    {
        ExtensionPages.Remove(id);
        ExtensionPinOrder = PinnedExtensionIds();
    }

    public void Record(Tab tab)
    {
        if (tab.Private || !Address.IsBookmark(tab.Url))
            return;
        if (History.Count > 0 && History[0].Url == tab.Url &&
            DateTimeOffset.UtcNow - History[0].At < TimeSpan.FromMinutes(2))
            History[0] = new(tab.Label, tab.Url, DateTimeOffset.UtcNow);
        else
            History.Insert(0, new(tab.Label, tab.Url, DateTimeOffset.UtcNow));
        if (History.Count > 20_000)
            History.RemoveRange(20_000, History.Count - 20_000);
    }

    public SitePreferences Site(Uri uri)
    {
        if (!Sites.TryGetValue(uri.IdnHost, out var site))
            Sites[uri.IdnHost] = site = new SitePreferences();
        return site;
    }

    public IEnumerable<(string Label, string Url)> Offers(string typed, bool afterHistory = false) =>
        global::Search.Core.History.Places(this, typed, afterHistory);

    public static IEnumerable<Bookmark> ImportBookmarks(string html)
    {
        var folders = new Stack<string>();
        var pending = "";
        foreach (Match token in BookmarkTokens().Matches(html))
        {
            if (token.Groups["heading"].Success)
                pending = Decode(token.Groups["heading"].Value);
            else if (token.Groups["open"].Success)
            {
                folders.Push(pending);
                pending = "";
            }
            else if (token.Groups["close"].Success)
                folders.TryPop(out _);
            else
            {
                var url = WebUtility.HtmlDecode(token.Groups["url"].Value);
                if (ImportArc.Page(url) is { } address)
                    yield return new(Decode(token.Groups["title"].Value), address.AbsoluteUri,
                        string.Join(" / ", folders.Reverse().Where(folder => folder.Length != 0)));
            }
        }
    }

    public static string ExportBookmarks(IEnumerable<Bookmark> bookmarks)
    {
        var output = new System.Text.StringBuilder("<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n");
        foreach (var group in bookmarks.Where(item => Address.IsBookmark(item.Url)).GroupBy(item => item.Folder))
        {
            if (group.Key.Length != 0)
                output.AppendLine($"<DT><H3>{WebUtility.HtmlEncode(group.Key)}</H3><DL><p>");
            foreach (var item in group)
                output.AppendLine($"<DT><A HREF=\"{WebUtility.HtmlEncode(item.Url)}\">{WebUtility.HtmlEncode(item.Title)}</A>");
            if (group.Key.Length != 0)
                output.AppendLine("</DL><p>");
        }
        output.AppendLine("</DL><p>");
        return output.ToString();
    }

    private static string Decode(string text) => WebUtility.HtmlDecode(Tags().Replace(text, "")).Trim();

    [GeneratedRegex(@"<h3\b[^>]*>(?<heading>.*?)</h3>|(?<open><dl\b[^>]*>)|(?<close></dl\s*>)|<a\b[^>]*\bhref\s*=\s*[""'](?<url>[^""']*)[""'][^>]*>(?<title>.*?)</a>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex BookmarkTokens();

    [GeneratedRegex(@"<[^>]+>")]
    private static partial Regex Tags();
}
