using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using System.Xml;

namespace Search.Core;

public sealed record FeedItem(Guid Id, string Title, string Link);
public sealed record FeedRead(string Title, Uri Feed, List<FeedItem> Items);

public static class Feed
{
    public const int Most = 12;
    public const int MaxBytes = 2_000_000;
    private static readonly HttpClient Client = new(new HttpClientHandler
    {
        UseCookies = false, UseDefaultCredentials = false, AutomaticDecompression = DecompressionMethods.All
    }) { Timeout = TimeSpan.FromSeconds(15) };

    public static Uri? Address(string? input)
    {
        var text = input?.Trim();
        if (string.IsNullOrEmpty(text) || text.Any(char.IsWhiteSpace)) return null;
        if (!text.Contains("://", StringComparison.Ordinal)) text = "https://" + text;
        return Uri.TryCreate(text, UriKind.Absolute, out var url) && Web(url) ? url : null;
    }

    private static bool Web(Uri url) => url.IsAbsoluteUri && url.Scheme is "http" or "https" &&
        url.Host.Length != 0 && url.UserInfo.Length == 0;

    private static Uri? Resolve(Uri page, string? value) =>
        !string.IsNullOrWhiteSpace(value) && Uri.TryCreate(page, value.Trim(), out var result) && Web(result) ? result : null;

    public static async Task<FeedRead> Load(Uri page, CancellationToken token = default)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(30));
        for (var attempt = 0; attempt < 2 && Web(page); attempt++)
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, page);
            request.Headers.Accept.ParseAdd("application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.9, text/html;q=0.5, */*;q=0.1");
            using var response = await Client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
            response.EnsureSuccessStatusCode();
            if (response.Content.Headers.ContentLength > MaxBytes) throw TooLarge();
            await using var stream = await response.Content.ReadAsStreamAsync(limit.Token).ConfigureAwait(false);
            using var buffer = new MemoryStream();
            var chunk = new byte[16384];
            int length;
            while ((length = await stream.ReadAsync(chunk, limit.Token).ConfigureAwait(false)) > 0)
            {
                if (buffer.Length + length > MaxBytes) throw TooLarge();
                buffer.Write(chunk, 0, length);
            }
            var data = buffer.ToArray();
            var source = response.RequestMessage?.RequestUri ?? page;
            if (Parse(data, source) is { } result) return result;
            if (attempt != 0 || Discover(data, source) is not { } found || found == source) break;
            page = found;
        }
        throw new InvalidDataException("This page doesn't contain or link to an RSS or Atom feed.");

        static InvalidDataException TooLarge() => new("This feed exceeds the 2 MB limit.");
    }

    private static readonly Regex Tags = new(@"<link\b[^>]*>", RegexOptions.NonBacktracking | RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    private static readonly Regex Attributes = new("""([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))""", RegexOptions.NonBacktracking);
    private static readonly Regex Html = new("<[^>]*>", RegexOptions.NonBacktracking);

    public static Uri? Discover(byte[] data, Uri page)
    {
        if (data.Length > MaxBytes) return null;
        string text;
        try { text = new UTF8Encoding(false, true).GetString(data); }
        catch (DecoderFallbackException) { text = Encoding.Latin1.GetString(data); }
        foreach (Match tag in Tags.Matches(text))
        {
            var fields = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (Match pair in Attributes.Matches(tag.Value))
                fields[pair.Groups[1].Value] = pair.Groups[2].Value + pair.Groups[3].Value + pair.Groups[4].Value;
            if (fields.GetValueOrDefault("type")?.ToLowerInvariant() is not ("application/atom+xml" or "application/rss+xml") ||
                fields.GetValueOrDefault("rel")?.Split(' ').Contains("alternate", StringComparer.OrdinalIgnoreCase) != true) continue;
            if (Resolve(page, WebUtility.HtmlDecode(fields.GetValueOrDefault("href"))) is { } address) return address;
        }
        return null;
    }

    public static List<FeedItem> KeepingIds(IEnumerable<FeedItem> fresh, IEnumerable<FeedItem> old)
    {
        var known = old.DistinctBy(item => item.Link).ToDictionary(item => item.Link, item => item.Id);
        return fresh.Select(item => known.TryGetValue(item.Link, out var id) ? item with { Id = id } : item).ToList();
    }

    private static string Clean(string text, bool html) =>
        string.Join(" ", WebUtility.HtmlDecode(html ? Html.Replace(text, "") : text)
            .Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));

    public static FeedRead? Parse(byte[] data, Uri source)
    {
        if (data.Length > MaxBytes || !Web(source)) return null;
        using var bytes = new MemoryStream(data);
        using var reader = XmlReader.Create(bytes, new XmlReaderSettings
        {
            XmlResolver = null, DtdProcessing = DtdProcessing.Prohibit, MaxCharactersInDocument = MaxBytes
        });
        var items = new List<FeedItem>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        string? title = null, post = null, link = null, guid = null, field = null;
        var text = new StringBuilder();
        var feed = false;
        var postDepth = -1;
        var fieldDepth = -1;
        var titleHtml = false;
        var channelDepth = -1;
        try
        {
            while (items.Count < Most && reader.Read())
            {
                var depth = reader.Depth;
                var name = reader.LocalName.ToLowerInvariant();
                if (reader.NodeType == XmlNodeType.Element)
                {
                    if (depth == 0)
                    {
                        if (name is not ("rss" or "rdf" or "feed")) return null;
                        feed = true;
                    }
                    if (reader.IsEmptyElement && name != "link" || field != null) continue;
                    if (name is "channel" or "feed" && postDepth < 0) channelDepth = depth;
                    if (name is "item" or "entry" && postDepth < 0)
                    {
                        postDepth = depth;
                        post = link = guid = null;
                    }
                    if (postDepth >= 0 && depth == postDepth + 1)
                    {
                        if (name == "link" && reader.GetAttribute("href") is { } href)
                        {
                            if (reader.GetAttribute("rel")?.ToLowerInvariant() is null or "alternate") link ??= href;
                            continue;
                        }
                        if (name is not ("link" or "title" or "guid") || reader.IsEmptyElement ||
                            name == "guid" && reader.GetAttribute("isPermaLink")?.ToLowerInvariant() == "false") continue;
                    }
                    else if (postDepth >= 0 || name != "title" || channelDepth < 0 || depth != channelDepth + 1) continue;
                    field = name;
                    fieldDepth = depth;
                    text.Clear();
                    titleHtml = reader.GetAttribute("type")?.ToLowerInvariant() is "html" or "xhtml";
                }
                else if (field != null && reader.NodeType is XmlNodeType.Text or XmlNodeType.CDATA or XmlNodeType.SignificantWhitespace or XmlNodeType.Whitespace)
                    text.Append(reader.Value);
                else if (reader.NodeType == XmlNodeType.EndElement)
                {
                    if (field != null && depth == fieldDepth)
                    {
                        var value = text.ToString().Trim();
                        if (field == "title" && postDepth < 0) title ??= Clean(value, false);
                        else if (field == "title") post = Clean(value, titleHtml);
                        else if (field == "link" && value.Length != 0) link ??= value;
                        else if (field == "guid") guid = value;
                        field = null;
                    }
                    if (depth == channelDepth) channelDepth = -1;
                    if (depth != postDepth) continue;
                    postDepth = -1;
                    if (Resolve(source, link ?? guid) is not { } url || !seen.Add(url.AbsoluteUri)) continue;
                    if (string.IsNullOrEmpty(post)) post = url.Host + (url.AbsolutePath == "/" ? "" : url.AbsolutePath);
                    items.Add(new(Guid.NewGuid(), string.Concat(post.EnumerateRunes().Take(300)), url.AbsoluteUri));
                }
            }
        }
        catch (XmlException) { /* A truncated feed can still supply earlier complete posts. */ }
        return feed ? new(string.IsNullOrEmpty(title) ? source.Host : title, source, items) : null;
    }
}

public sealed class FeedItemsConverter : JsonConverter<List<FeedItem>?>
{
    public override List<FeedItem>? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        using var data = JsonDocument.ParseValue(ref reader);
        if (data.RootElement.ValueKind != JsonValueKind.Array) return null;
        var items = new List<FeedItem>();
        foreach (var row in data.RootElement.EnumerateArray().Take(Feed.Most))
        {
            try
            {
                if (row.Deserialize<FeedItem>(options) is { Title: not null } item &&
                    Feed.Address(item.Link) is { } link) items.Add(item with { Link = link.AbsoluteUri });
            }
            catch (JsonException) { }
        }
        return items;
    }

    public override void Write(Utf8JsonWriter writer, List<FeedItem>? value, JsonSerializerOptions options)
        => JsonSerializer.Serialize(writer, value, options);
}
