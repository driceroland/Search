using System.Globalization;
using System.Net;
using System.Text.RegularExpressions;

namespace Search.Core;

public sealed record SearchEngine(string Name, string Template, string? Suggestions = null)
{
    public static readonly SearchEngine[] BuiltIn =
    [
        new("Google", "https://www.google.com/search?q=%s", "https://suggestqueries.google.com/complete/search?client=firefox&q=%s"),
        new("DuckDuckGo", "https://duckduckgo.com/?q=%s", "https://duckduckgo.com/ac/?type=list&q=%s"),
        new("Bing", "https://www.bing.com/search?q=%s", "https://www.bing.com/osjson.aspx?query=%s"),
        new("Brave", "https://search.brave.com/search?q=%s"),
        new("Kagi", "https://kagi.com/search?q=%s"),
        new("Startpage", "https://www.startpage.com/sp/search?query=%s"),
        new("Ecosia", "https://www.ecosia.org/search?q=%s")
    ];

    public Uri Search(string query) => Expand(Template, query) ?? Expand(BuiltIn[0].Template, query)!;

    public static Uri? Expand(string? template, string input) =>
        template?.Contains("%s", StringComparison.Ordinal) == true &&
        Uri.TryCreate(template.Replace("%s", "a", StringComparison.Ordinal), UriKind.Absolute, out var first) &&
        Uri.TryCreate(template.Replace("%s", "b", StringComparison.Ordinal), UriKind.Absolute, out var second) &&
        first.Host == second.Host && first.Host.Length > 0 &&
        Uri.TryCreate(template.Replace("%s", Uri.EscapeDataString(input), StringComparison.Ordinal), UriKind.Absolute, out var url) &&
        url.Scheme is "http" or "https" && url.UserInfo.Length == 0 ? url : null;
}

public static partial class Address
{
    public const string Blank = "about:blank";
    public const string Settings = "search://settings/";
    public const string Downloads = "search://downloads/";

    public static Uri Resolve(string text, SearchEngine engine, bool forceSearch = false)
    {
        text = text.Trim();
        if (!forceSearch && TryNavigate(text, out var url))
            return url;
        if (!forceSearch && Uri.TryCreate(text, UriKind.Absolute, out var credentials) &&
            credentials.Scheme is "http" or "https" && credentials.UserInfo.Length > 0)
            return WithoutCredentials(credentials);
        return text.Length == 0 ? new Uri(Blank) : engine.Search(text);
    }

    public static Uri WithoutCredentials(Uri url) =>
        url.UserInfo.Length == 0 ? url : new UriBuilder(url) { UserName = "", Password = "" }.Uri;

    public static Uri Reachable(Uri url)
    {
        if (url.Scheme is not ("http" or "https")) return url;
        if (url.Host == "0.0.0.0") return new UriBuilder(url) { Host = "localhost" }.Uri;
        if (url.Host == "youtube.com" && url.IsDefaultPort &&
            !url.OriginalString.Split(new[] { "://" }, 2, StringSplitOptions.None)[^1].Split('/', '?', '#')[0].Contains(':'))
            return new UriBuilder(url) { Scheme = "https", Host = "www.youtube.com", Port = -1 }.Uri;
        return url;
    }

    public static bool IsInternal(string? address) => address is Settings or Downloads;

    public static bool IsPage(Uri? uri) => IsWebContent(uri) || IsInternal(uri?.AbsoluteUri);

    public static bool IsWebContent(Uri? uri) => uri is not null &&
        (uri.Scheme is "http" or "https" or "file" || uri.AbsoluteUri == Blank);

    public static bool IsBookmark(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https";

    public static bool TryNavigate(string text, out Uri url)
    {
        url = null!;
        if (text.Length == 0 || text.Any(char.IsControl))
            return false;
        if (Uri.TryCreate(text, UriKind.Absolute, out var exact) && IsPage(exact))
        {
            if (exact.IsFile && !Path.IsPathFullyQualified(text) &&
                !text.StartsWith("file:", StringComparison.OrdinalIgnoreCase))
                return false;
            if (exact.IsFile && text.StartsWith('/') && !text.StartsWith("//", StringComparison.Ordinal))
                return false;
            if (!exact.IsFile && (text.Any(char.IsWhiteSpace) || exact.UserInfo.Length > 0))
                return false;
            return Canonical(exact, out url);
        }

        if (text.Any(char.IsWhiteSpace) || text.Contains('@') ||
            !Uri.TryCreate(text.StartsWith("//", StringComparison.Ordinal) ? "https:" + text : "https://" + text,
                UriKind.Absolute, out var guessed) || guessed.UserInfo.Length > 0)
            return false;

        var host = guessed.IdnHost.TrimEnd('.');
        if (IsLocal(host))
        {
            url = new UriBuilder(guessed) { Scheme = "http", Port = guessed.IsDefaultPort ? -1 : guessed.Port }.Uri;
            return true;
        }
        if (IPAddress.TryParse(host.Trim('[', ']'), out _))
        {
            url = guessed;
            return true;
        }
        if (!host.Contains('.') || guessed.HostNameType != UriHostNameType.Dns)
            return false;
        var suffix = host.Split('.')[^1];
        if (suffix.Length < 2 || !suffix.Any(char.IsAsciiLetter))
            return false;
        try { _ = new IdnMapping().GetUnicode(host); }
        catch (ArgumentException) { return false; }
        return Canonical(guessed, out url);
    }

    private static bool Canonical(Uri input, out Uri url)
    {
        url = input;
        if (input.Scheme is not ("http" or "https") || !InternationalDomain.IsInternational(input.Host)) return true;
        var host = InternationalDomain.ToAscii(input.Host);
        if (host == null)
        {
            if (InternationalDomain.CanCheckDisplay) return false;
            try { host = new IdnMapping { UseStd3AsciiRules = true }.GetAscii(input.Host); }
            catch (ArgumentException) { return false; }
        }
        url = new UriBuilder(input) { Host = host }.Uri;
        return true;
    }

    public static string Displayed(Uri link, bool siteOnly = false)
    {
        link = WithoutCredentials(link);
        if (link.Scheme is not ("http" or "https")) return Clean(link.AbsoluteUri);
        var ascii = link.IdnHost;
        var host = InternationalDomain.Displayed(ascii) ?? ascii;
        if (siteOnly) return host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;
        var full = new UriBuilder(link) { Host = ascii }.Uri.AbsoluteUri;
        if (host == ascii) return Clean(full);
        var start = link.Scheme.Length + 3;
        if (!full.AsSpan(start).StartsWith(ascii, StringComparison.OrdinalIgnoreCase)) return Clean(full);
        var shown = full[..start] + host + full[(start + ascii.Length)..];
        return Clean(TryNavigate(shown, out var back) && back.AbsoluteUri == full ? shown : full);
    }

    public static string Editable(Uri page)
    {
        var shown = Displayed(page);
        if (page.Scheme is not ("http" or "https")) return shown;
        var shorter = shown[(page.Scheme.Length + 3)..];
        if (page.PathAndQuery == "/" && page.Fragment.Length == 0) shorter = shorter.TrimEnd('/');
        if (!TryNavigate(shorter, out var destination)) return shown;
        return destination.AbsoluteUri == new UriBuilder(WithoutCredentials(page)) { Host = page.IdnHost }.Uri.AbsoluteUri
            ? shorter : shown;
    }

    public static string Pretty(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var link) || link.Scheme is not ("http" or "https")) return Clean(url);
        var host = Displayed(link, siteOnly: true);
        return link.AbsolutePath == "/" ? host : host + Clean(link.AbsolutePath);
    }

    public static string? Copied(string text, int start, int length, Uri? page, bool fullField = false)
    {
        if (page is not { Scheme: "https" or "http" } || start != 0 || length != text.Length ||
            text != (fullField ? Displayed(page) : Editable(page))) return null;
        var original = new UriBuilder(WithoutCredentials(page)) { Host = page.IdnHost }.Uri.AbsoluteUri;
        return original == text ? null : original;
    }

    private static bool IsLocal(string host)
    {
        if (IPAddress.TryParse(host.Trim('[', ']'), out var ip))
        {
            if (IPAddress.IsLoopback(ip) || ip.Equals(IPAddress.Any) || ip.Equals(IPAddress.IPv6Any) ||
                ip.IsIPv6LinkLocal || ip.IsIPv6UniqueLocal)
                return true;
            var bytes = ip.GetAddressBytes();
            return bytes.Length == 4 && (bytes[0] == 10 || bytes[0] == 192 && bytes[1] == 168 ||
                bytes[0] == 172 && bytes[1] is >= 16 and <= 31 || bytes[0] == 169 && bytes[1] == 254);
        }
        return host.Equals("localhost", StringComparison.OrdinalIgnoreCase) || host.EndsWith(".localhost", StringComparison.OrdinalIgnoreCase) ||
            new[] { ".local", ".lan", ".home", ".home.arpa", ".localdomain", ".internal" }
                .Any(suffix => host.EndsWith(suffix, StringComparison.OrdinalIgnoreCase));
    }

    public static string Display(string? url, bool full = false)
    {
        if (url is null || url == Blank)
            return "";
        if (url == Settings)
            return "Settings";
        if (url == Downloads)
            return "Downloads";
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri))
            return "";
        if (uri.IsFile)
            return Clean(uri.LocalPath);
        var host = uri.IdnHost;
        var site = uri.IsDefaultPort ? host : $"{host}:{uri.Port}";
        return Clean(full ? uri.Scheme + "://" + site + uri.PathAndQuery + uri.Fragment :
            uri.Scheme == "http" ? "http://" + site : site);
    }

    public static bool CanSuggest(string text) => text.Trim().Length >= 2 &&
        !TryNavigate(text.Trim(), out _) && !SensitiveInput().IsMatch(text);

    public static string Clean(string value) => DirectionAndControl().Replace(value, "");

    [GeneratedRegex(@"[@/\\:]|\b(?:[a-zA-Z0-9_-]{24,}|[0-9]{6,})\b")]
    private static partial Regex SensitiveInput();

    [GeneratedRegex(@"[\p{Cc}\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]")]
    private static partial Regex DirectionAndControl();
}
