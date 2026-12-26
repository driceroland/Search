using System.Globalization;
using System.Net;
using System.Text.RegularExpressions;

namespace Search.Core;

public static partial class Address
{
    public const string Blank = "about:blank";
    public const string Settings = "search://settings/";
    public const string Downloads = "search://downloads/";
    public const string History = "search://history/";

    public static Uri Resolve(string text, SearchEngine engine, bool forceSearch = false)
    {
        text = text.Trim();
        if (!forceSearch) return Destination(text, engine, []);
        return text.Length == 0 ? new Uri(Blank) : engine.Search(text);
    }

    // Only a committed destination may touch the file system. The same text in the
    // suggestion list, pasted as a link or dropped into a page is never probed.
    public static Uri? LocalFile(string input, string? home = null)
    {
        var path = input.Trim();
        if (path.Length < 3 || path.Any(char.IsControl)) return null;
        try
        {
            if (path.StartsWith("~/", StringComparison.Ordinal) || path.StartsWith(@"~\", StringComparison.Ordinal))
            {
                var rest = path[2..];
                if (Path.IsPathRooted(rest)) return null;
                path = Path.Combine(home ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), rest);
            }
            if (!Path.IsPathFullyQualified(path)) return null;
            if (OperatingSystem.IsWindows())
            {
                // No network paths, device namespaces, special files or alternate streams.
                if (!char.IsAsciiLetter(path[0]) || path[1] != ':' || path[2] is not ('/' or '\\') ||
                    path.AsSpan(2).Contains(':')) return null;
            }
            else if (!path.StartsWith('/') || path.StartsWith("//", StringComparison.Ordinal) ||
                path.StartsWith("/dev/", StringComparison.Ordinal)) return null;
            path = Path.GetFullPath(path);
            if (!RegularFile(File.GetAttributes(path)) || !File.Exists(path)) return null;
            var url = new Uri(path, UriKind.Absolute);
            return url.IsFile && url.Query.Length == 0 && url.Fragment.Length == 0 && url.LocalPath == path ? url : null;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or
            NotSupportedException or UriFormatException) { return null; }
    }

    public static bool RegularFile(FileAttributes attributes) =>
        (attributes & (FileAttributes.Directory | FileAttributes.Device | FileAttributes.ReparsePoint)) == 0;

    public static Uri? OtherApp(string input, Func<Uri, bool> available)
    {
        var text = input.Trim();
        var colon = text.IndexOf("://", StringComparison.Ordinal);
        if (colon < 2 || text.Any(c => char.IsWhiteSpace(c) || char.IsControl(c) || c == '\\') ||
            !Uri.CheckSchemeName(text[..colon]) || !Uri.TryCreate(text, UriKind.Absolute, out var link) ||
            link.Scheme is "http" or "https" or "file" or "about" or "data" or "search" or "blob" or "javascript" ||
            !available(link)) return null;
        return link;
    }

    public static Uri Destination(string value, SearchEngine engine, IEnumerable<KeyValuePair<string, string>> keywords)
    {
        var text = value.Trim();
        if (LocalFile(text) is { } file) return file;
        if (TryNavigate(text, out var link)) return link;
        if (Keyword.Match(text, keywords) is { } keyword &&
            SearchEngine.Expand(keyword.Template, keyword.Words) is { } site) return site;
        if (Uri.TryCreate(text, UriKind.Absolute, out var credentials) &&
            credentials.Scheme is "http" or "https" && credentials.UserInfo.Length > 0 &&
            Canonical(WithoutCredentials(credentials), out var safe))
            return safe;
        return text.Length == 0 ? new Uri(Blank) : engine.Search(text);
    }

    public static Uri WithoutCredentials(Uri url) =>
        url.UserInfo.Length == 0 ? url : new UriBuilder(url) { UserName = "", Password = "" }.Uri;

    public static Uri? Pasted(string value)
    {
        var text = value.Trim();
        return !DirectionAndControl().IsMatch(text) && TryNavigate(text, out var address) &&
            address.Scheme is "http" or "https" ? address : null;
    }

    public static Uri Reachable(Uri url)
    {
        if (url.Scheme is not ("http" or "https")) return url;
        if (url.Host == "0.0.0.0") return new UriBuilder(url) { Host = "localhost" }.Uri;
        if (url.Host == "youtube.com" && url.IsDefaultPort &&
            !url.OriginalString.Split(new[] { "://" }, 2, StringSplitOptions.None)[^1].Split('/', '?', '#')[0].Contains(':'))
            return new UriBuilder(url) { Scheme = "https", Host = "www.youtube.com", Port = -1 }.Uri;
        return url;
    }

    public static bool IsInternal(string? address) => address is Settings or Downloads or History;

    public static bool IsPage(Uri? uri) => IsWebContent(uri) || IsInternal(uri?.AbsoluteUri);

    public static bool IsWebContent(Uri? uri) => uri is not null &&
        (uri.Scheme is "http" or "https" or "file" || uri.AbsoluteUri == Blank);

    public static bool IsBookmark(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https";

    public static bool TryNavigate(string text, out Uri url)
    {
        url = null!;
        text = text.Trim();
        if (text.Length == 0 || text.Any(char.IsControl))
            return false;
        if (Uri.TryCreate(text, UriKind.Absolute, out var exact) && IsPage(exact))
        {
            if (exact.IsFile && !text.StartsWith("file:", StringComparison.OrdinalIgnoreCase)) return false;
            if (!exact.IsFile && (text.Any(char.IsWhiteSpace) || exact.UserInfo.Length > 0))
                return false;
            return Canonical(exact, out url);
        }

        if (text.Contains("://") || text.Any(char.IsWhiteSpace) || text.Contains('@') ||
            !Uri.TryCreate(text.StartsWith("//", StringComparison.Ordinal) ? "https:" + text : "https://" + text,
                UriKind.Absolute, out var guessed) || guessed.UserInfo.Length > 0)
            return false;

        string host;
        try { host = guessed.IdnHost.TrimEnd('.'); }
        catch (UriFormatException) { return false; }
        if (IsLocal(host))
            return Canonical(new UriBuilder(guessed) { Scheme = "http", Port = guessed.IsDefaultPort ? -1 : guessed.Port }.Uri,
                out url);
        if (IPAddress.TryParse(host.Trim('[', ']'), out _))
        {
            url = guessed;
            return true;
        }
        if (!host.Contains('.') || guessed.HostNameType != UriHostNameType.Dns)
            return false;
        var suffix = host.Split('.')[^1];
        if (suffix.Length < 2 || !suffix.StartsWith("xn--", StringComparison.OrdinalIgnoreCase) && !suffix.All(char.IsAsciiLetter) ||
            host.Split('.').Any(label => label.Length == 0 || label.StartsWith('-') || label.EndsWith('-') ||
                label.Any(c => !char.IsAsciiLetterOrDigit(c) && c != '-')))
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
            if (InternationalDomain.CanConvert) return false;
            try { host = new IdnMapping { UseStd3AsciiRules = true }.GetAscii(input.Host); }
            catch (ArgumentException) { return false; }
        }
        url = new UriBuilder(input) { Host = host }.Uri;
        return true;
    }

    public static string Displayed(Uri link, bool siteOnly = false)
    {
        if (link.Scheme is not ("http" or "https")) return Clean(ForCopy(link));
        var ascii = link.IdnHost;
        var host = InternationalDomain.Displayed(ascii) ?? ascii;
        if (siteOnly) return host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;
        var full = ForCopy(link);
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
        return destination.AbsoluteUri == ForCopy(page) ? shorter : shown;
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
        var original = ForCopy(page);
        return original == text ? null : original;
    }

    public static string ForCopy(Uri address)
    {
        var safe = WithoutCredentials(address);
        return safe.Scheme is "http" or "https" ? new UriBuilder(safe) { Host = safe.IdnHost }.Uri.AbsoluteUri : safe.AbsoluteUri;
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
        if (full && uri.Scheme is "http" or "https") return Displayed(uri);
        var ascii = uri.IdnHost;
        var host = InternationalDomain.Displayed(ascii) ?? ascii;
        var site = uri.IsDefaultPort ? host : $"{host}:{uri.Port}";
        return Clean(full ? uri.Scheme + "://" + site + uri.PathAndQuery + uri.Fragment :
            uri.Scheme == "http" ? "http://" + site : site);
    }

    public static bool CanSuggest(string text) => EngineSuggest.Sendable(text);

    public static string Clean(string value) => DirectionAndControl().Replace(value, "");

    [GeneratedRegex(@"[\p{Cc}\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]")]
    private static partial Regex DirectionAndControl();
}
