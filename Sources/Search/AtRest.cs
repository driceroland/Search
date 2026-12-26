using System.Net;

namespace Search.Core;

public sealed record AtRest(AtRest.Kind PageKind, string Lead, string Name, string Tail)
{
    public enum Kind { Secure, NotSecure, File, Other }

    public const string NotSecure = "Not secure";
    public bool Warns => PageKind == Kind.NotSecure || PageKind == Kind.Secure &&
        (Lead + Name).Split('.').Any(label => label.StartsWith("xn--", StringComparison.Ordinal));
    public string Text => (PageKind == Kind.NotSecure ? NotSecure + " — " : "") + Lead + Name + Tail;

    private static readonly Dictionary<string, AtRest?> Cache = new(StringComparer.Ordinal);

    public static AtRest? Said(Uri? url, bool always)
    {
        var rest = Of(url);
        return always || rest?.Warns == true ? rest : null;
    }

    public static AtRest? Of(Uri? url)
    {
        if (url is not { IsAbsoluteUri: true } || url.Scheme == "about") return null;
        lock (Cache)
        {
            if (Cache.TryGetValue(url.OriginalString, out var saved)) return saved;
            if (Cache.Count == 256) Cache.Clear();
            return Cache[url.OriginalString] = Make(url);
        }
    }

    private static AtRest? Make(Uri url)
    {
        switch (url.Scheme)
        {
            case "http":
            case "https":
                string ascii;
                try { ascii = url.IdnHost.Trim('[', ']', '.').ToLowerInvariant(); }
                catch (UriFormatException) { return null; }
                if (ascii.Length == 0) return null;
                var ip = IPAddress.TryParse(ascii, out var address);
                var loopback = ip ? IPAddress.IsLoopback(address!) : ascii == "localhost" ||
                    ascii.EndsWith(".localhost", StringComparison.Ordinal);
                var bare = !ip && ascii.StartsWith("www.", StringComparison.Ordinal) && ascii.Count(c => c == '.') > 1
                    ? ascii[4..] : ascii;
                var domain = ip ? bare : Registrable.Domain(bare, Registrable.PublicSuffix);
                var shown = ip && ascii.Contains(':') ? "[" + ascii + "]" : InternationalDomain.Displayed(bare) ?? bare;
                var labels = shown.Split('.');
                var nameCount = domain.Count(c => c == '.') + 1;
                var split = ip ? 0 : labels.Length - nameCount;
                var lead = split > 0 ? string.Join('.', labels, 0, split) + "." : "";
                var name = split > 0 ? string.Join('.', labels, split, nameCount) : shown;
                var tail = url.IsDefaultPort ? "" : FormattableString.Invariant($":{url.Port}");
                return new(url.Scheme == "https" || loopback ? Kind.Secure : Kind.NotSecure, lead, name, tail);
            case "file":
                var path = url.LocalPath.TrimEnd('/', '\\');
                var file = Address.Clean(path[(Math.Max(path.LastIndexOf('/'), path.LastIndexOf('\\')) + 1)..]);
                return new(Kind.File, "", file.Length == 0 || path.Length == 2 && path[1] == ':' ? "File" : file, "");
            case "chrome-extension":
            case "webkit-extension":
                return new(Kind.Other, "", "Extension page", "");
            default:
                return new(Kind.Other, "", "Not a website", "");
        }
    }
}
