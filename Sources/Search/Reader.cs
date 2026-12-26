using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    public bool ReaderFollowsLook { get; set; } = true;
    public bool ReadsTwins { get; set; }
    public Look ReaderLook { get; set; }

    [JsonIgnore] public Look ArticleLook =>
        ReaderFollowsLook ? Enum.IsDefined(ReaderLook) ? ReaderLook : Look.System : Look.Light;
}

/// The website may publish its own Markdown copy of an article. All network
/// work stays in the initiating WebView2 document, under its profile's rules.
public static class Reader
{
    public const int Limit = 4_000_000;
    public const int MinSize = 12;
    public const int DefaultSize = 18;
    public const int MaxSize = 32;

    public static double TextSize(double preferred) =>
        double.IsFinite(preferred) ? Math.Clamp(preferred, MinSize, MaxSize) : DefaultSize;

    public static double StepTextSize(double preferred, bool larger) =>
        TextSize(TextSize(preferred) + (larger ? 1 : -1));

    public sealed record Request(Uri Address, bool Named)
    {
        public int Timeout => Named ? 5000 : 1500;
    }

    private static bool Web(Uri address) =>
        address.IsAbsoluteUri && address.Scheme is "http" or "https" && address.UserInfo.Length == 0;

    public static bool SameOrigin(Uri page, Uri candidate) =>
        Web(page) && Web(candidate) && page.Scheme == candidate.Scheme &&
        page.Port == candidate.Port && page.IdnHost.Equals(candidate.IdnHost, StringComparison.OrdinalIgnoreCase);

    private static bool MarkdownPath(Uri page) => page.AbsolutePath.EndsWith(".md", StringComparison.OrdinalIgnoreCase) ||
        page.AbsolutePath.EndsWith(".markdown", StringComparison.OrdinalIgnoreCase);

    private static string MediaType(string? type) => type?.Split(';', 2)[0].Trim().ToLowerInvariant() ?? "";

    public static bool IsOwnCopy(Uri page, string? contentType) => Web(page) &&
        (MediaType(contentType) is "text/markdown" or "text/x-markdown" ||
            MediaType(contentType) == "text/plain" && MarkdownPath(page));

    public static IEnumerable<Request> Requests(Uri page, bool enabled, IEnumerable<string> alternatives)
    {
        if (!enabled || !Web(page)) yield break;
        Uri? named = null;
        foreach (var link in alternatives)
        {
            if (string.IsNullOrWhiteSpace(link) || link.Length > 16384 ||
                !Uri.TryCreate(page, link, out var address) || !SameOrigin(page, address)) continue;
            named = new UriBuilder(address) { Fragment = "" }.Uri;
            yield return new(named, true);
            break;
        }
        if (MarkdownPath(page)) yield break;
        var guessed = new UriBuilder(page) { Fragment = "" };
        guessed.Path += guessed.Path.EndsWith('/') ? "index.html.md" : ".md";
        if (named != guessed.Uri) yield return new(guessed.Uri, false);
    }

    public static bool Accepts(string? contentType, bool named) => MediaType(contentType) switch
    {
        "text/markdown" or "text/x-markdown" => true,
        "text/plain" => named,
        _ => false
    };

    public static bool IsMarkdownText(string? text)
    {
        if (text == null || text.Length > Limit) return false;
        var body = text.AsSpan().TrimStart();
        return !body.IsEmpty && !body.StartsWith("<!doctype", StringComparison.OrdinalIgnoreCase) &&
            !body.StartsWith("<html", StringComparison.OrdinalIgnoreCase);
    }

    public static Markdown.Document? Twin(Uri page, Request request, Uri response, string? mediaType, string? text)
    {
        if (!SameOrigin(page, request.Address) || !SameOrigin(page, response) ||
            !Accepts(mediaType, request.Named) || !IsMarkdownText(text)) return null;
        var document = Markdown.Page(text!, response);
        return document.Html.Length == 0 ? null : document;
    }

    public static string Credit(Uri page)
    {
        var host = page.Authority;
        if (host.StartsWith("www.", StringComparison.OrdinalIgnoreCase)) host = host[4..];
        return host + " · markdown";
    }
}
