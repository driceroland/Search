using System.Globalization;
using System.Net;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace Search.Core;

public sealed record SearchSite(string Name, string Host, string Template, params string[] Aliases)
{
    public Uri? Url(string words) => string.IsNullOrWhiteSpace(words) ? null : SearchEngine.Expand(Template, words.Trim());
}

public static partial class SiteSearch
{
    public const int MaximumLearned = 40;
    private const int DescriptionLimit = 64 * 1024;
    private static readonly HttpClient Descriptions = new(new HttpClientHandler
    {
        AllowAutoRedirect = false, UseCookies = false, UseDefaultCredentials = false
    }) { MaxResponseContentBufferSize = DescriptionLimit, Timeout = TimeSpan.FromSeconds(10) };

    public static bool SameSite(string host, Uri link) => link.Scheme is "http" or "https" && link.UserInfo.Length == 0 &&
        Registrable.SameSite(Bare(host.Split('/')[0]), Bare(link.IdnHost), Registrable.PublicSuffix);

    public static bool CanDiscover(Uri page, IEnumerable<SearchSite> learned) =>
        page.Scheme == "https" && page.UserInfo.Length == 0 && page.AbsolutePath == "/" &&
        !BuiltIn.Any(site => SameSite(site.Host, page)) && !learned.Any(site => site.Host == Bare(page.IdnHost));

    public static SearchSite? Adopt(string host, string template)
    {
        if (string.IsNullOrEmpty(host) || Uri.CheckHostName(host) == UriHostNameType.Unknown ||
            !Keyword.Accepts(template) || SearchEngine.Expand(template, "word") is not { } target ||
            !SameSite(host, target)) return null;
        host = Bare(host.ToLowerInvariant());
        return new SearchSite(host, host, template);
    }

    public static SearchSite? ParseDescription(Uri page, byte[] description)
    {
        if (description.Length > DescriptionLimit || page.Scheme != "https") return null;
        try
        {
            using var stream = new MemoryStream(description);
            using var reader = XmlReader.Create(stream, new XmlReaderSettings
            {
                XmlResolver = null, DtdProcessing = DtdProcessing.Prohibit, MaxCharactersInDocument = DescriptionLimit
            });
            var document = XDocument.Load(reader);
            var template = document.Descendants().FirstOrDefault(element =>
                element.Name.LocalName == "Url" &&
                string.Equals((string?)element.Attribute("type"), "text/html", StringComparison.OrdinalIgnoreCase) &&
                string.Equals((string?)element.Attribute("method") ?? "get", "get", StringComparison.OrdinalIgnoreCase) &&
                element.Attribute("template") != null)?.Attribute("template")?.Value;
            if (template == null) return null;
            template = OptionalParameter().Replace(template.Replace("{searchTerms}", "%s", StringComparison.Ordinal), "");
            return template.Contains('{') ? null : Adopt(page.IdnHost, template);
        }
        catch (XmlException) { return null; }
    }

    [GeneratedRegex(@"\{[^{}]*\?\}", RegexOptions.NonBacktracking)]
    private static partial Regex OptionalParameter();

    public static async Task<SearchSite?> Discover(Uri page, Uri description, CancellationToken token,
        HttpClient? client = null)
    {
        if (!CanDiscover(page, [])) return null;
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(10));
        for (var hop = 0; hop <= 5 && description.Scheme == "https" && SameSite(page.IdnHost, description); hop++)
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, description);
            request.Headers.CacheControl = new() { NoCache = true, NoStore = true };
            using var response = await (client ?? Descriptions).SendAsync(request, limit.Token);
            if (response.StatusCode == HttpStatusCode.OK)
                return ParseDescription(page, await response.Content.ReadAsByteArrayAsync(limit.Token));
            if ((int)response.StatusCode is not (301 or 302 or 303 or 307 or 308) ||
                response.Headers.Location is not { } location || !Uri.TryCreate(description, location, out var next))
                return null;
            description = next;
        }
        return null;
    }

    private static string Language => CultureInfo.CurrentUICulture.TwoLetterISOLanguageName is { Length: 2 or 3 } code &&
        code != "iv" && code.All(char.IsAsciiLetter) ? code : "en";
    private static string Amazon => RegionInfo.CurrentRegion.TwoLetterISORegionName switch
    {
        "FR" => "amazon.fr", "DE" or "AT" => "amazon.de", "GB" or "IE" => "amazon.co.uk",
        "IT" => "amazon.it", "ES" => "amazon.es", "NL" => "amazon.nl", "BE" => "amazon.com.be",
        "JP" => "amazon.co.jp", "CA" => "amazon.ca", "AU" => "amazon.com.au", "IN" => "amazon.in",
        "BR" => "amazon.com.br", "MX" => "amazon.com.mx", _ => "amazon.com"
    };

    private static string Bare(string host) => host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;

    public static string? BareHost(string template) =>
        SearchEngine.Expand(template, "word") is { } sample ? Bare(sample.IdnHost) : null;

    public static IEnumerable<SearchSite> Shortcuts(IEnumerable<KeyValuePair<string, string>> keywords)
    {
        foreach (var (key, template) in keywords)
        {
            if (!Keyword.Accepts(template) || BareHost(template) is not { Length: > 0 } host) continue;
            var first = host.Split('.')[0];
            var name = first.Length == 0 ? key : char.ToUpperInvariant(first[0]) + first[1..].ToLowerInvariant();
            yield return new SearchSite(name, host, template, key.Trim().ToLowerInvariant());
        }
    }

    public static SearchSite? Match(string typed, IEnumerable<KeyValuePair<string, string>> keywords,
        IEnumerable<Visit>? visits = null, IEnumerable<SearchSite>? learned = null)
    {
        var word = string.Join(' ', typed.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)).ToLowerInvariant();
        if (word.Length < 2 || word.Contains('/')) return null;
        var spaced = word.Contains(' ');
        var found = new List<(SearchSite Site, int Length, bool Whole, bool Local)>();
        foreach (var site in BuiltIn.Concat(Shortcuts(keywords)))
        {
            IEnumerable<string> names = spaced ? [site.Name] :
                new[] { site.Name.Replace(" ", ""), Bare(site.Host) }.Concat(site.Aliases);
            var length = names.Where(name => name.StartsWith(word, StringComparison.OrdinalIgnoreCase))
                .Select(name => name.Length).DefaultIfEmpty(0).Min();
            if (length > 0) found.Add((site, length, length == word.Length, true));
        }
        if (!spaced && learned != null)
            foreach (var site in learned.Where(site => site.Host.StartsWith(word, StringComparison.OrdinalIgnoreCase)))
                found.Add((site, site.Host.Length, word == site.Host || word == site.Host.Split('.')[0], false));
        var exact = found.Any(match => match.Whole);
        if (exact) found.RemoveAll(match => !match.Whole);
        if (found.Count < 2) return found.FirstOrDefault().Site;
        var counts = found.Select(item => item.Site.Host).Distinct().ToDictionary(host => host, _ => 0);
        if (visits != null)
            foreach (var visit in visits)
                if (Uri.TryCreate(visit.Url, UriKind.Absolute, out var link) && Bare(link.IdnHost) is { } host && counts.ContainsKey(host))
                    counts[host]++;
        var ranked = found.OrderByDescending(item => item.Local).ThenBy(item => item.Length)
            .ThenByDescending(item => counts[item.Site.Host]).ToList();
        var first = ranked[0].Site;
        var busiest = ranked.MaxBy(item => counts[item.Site.Host]).Site;
        return !exact && counts[busiest.Host] >= 10 && counts[busiest.Host] >= 3 * counts[first.Host] ? busiest : first;
    }

    public static string? Words(Uri page, string template)
    {
        const string mark = "SEARCHWORDS";
        if (page.Scheme is not ("http" or "https") || SearchEngine.Expand(template, mark) is not { } link ||
            Bare(link.IdnHost) != Bare(page.IdnHost) || (link.IsDefaultPort ? 0 : link.Port) != (page.IsDefaultPort ? 0 : page.Port))
            return null;
        string? result;
        var key = Query(link).FirstOrDefault(pair => pair.Value == mark).Key;
        if (key != null)
        {
            if (link.AbsolutePath != page.AbsolutePath && link.AbsolutePath + "/" != page.AbsolutePath &&
                link.AbsolutePath != page.AbsolutePath + "/") return null;
            result = Query(page).FirstOrDefault(pair => pair.Key == key).Value;
        }
        else
        {
            if (!link.AbsolutePath.EndsWith(mark, StringComparison.Ordinal)) return null;
            var path = link.AbsolutePath[..^mark.Length];
            if (!page.AbsolutePath.StartsWith(path, StringComparison.Ordinal)) return null;
            var encoded = page.AbsolutePath[path.Length..];
            if (encoded.Contains('/')) return null;
            result = Uri.UnescapeDataString(encoded);
        }
        var words = result?.Trim();
        return words is { Length: > 0 and <= 200 } && !words.Any(char.IsControl) ? words : null;
    }

    private static IEnumerable<(string Key, string Value)> Query(Uri url)
    {
        foreach (var pair in url.Query.TrimStart('?').Split('&'))
        {
            var index = pair.IndexOf('=');
            if (index >= 0) yield return (WebUtility.UrlDecode(pair[..index]), WebUtility.UrlDecode(pair[(index + 1)..]));
        }
    }

    public static IEnumerable<string> Past(SearchSite site, IEnumerable<Visit> history, int limit = 50) =>
        history.OrderByDescending(visit => visit.At).Select(visit => Uri.TryCreate(visit.Url, UriKind.Absolute, out var page)
            ? Words(page, site.Template) : null).OfType<string>().Distinct(StringComparer.OrdinalIgnoreCase).Take(limit);
}
