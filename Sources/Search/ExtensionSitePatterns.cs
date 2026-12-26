using System.Globalization;
using System.Text;

namespace Search.Core;

internal static class ExtensionSitePatterns
{
    internal static bool Matches(string pattern, Uri page, bool usePath)
    {
        if (pattern == "<all_urls>") return true;

        var schemeEnd = pattern.IndexOf("://", StringComparison.Ordinal);
        if (schemeEnd < 0) return false;
        var scheme = pattern[..schemeEnd];
        if (scheme != "*" && scheme != page.Scheme) return false;

        var hostStart = schemeEnd + 3;
        var pathStart = pattern.IndexOf('/', hostStart);
        if (pathStart <= hostStart) return false;
        var authority = pattern[hostStart..pathStart];
        if (!MatchesAuthority(authority, page)) return false;
        if (!usePath) return true;

        var path = pattern[pathStart..];
        var request = page.GetComponents(UriComponents.PathAndQuery, UriFormat.SafeUnescaped);
        return MatchesPath(path, request) || (request != page.PathAndQuery && MatchesPath(path, page.PathAndQuery));
    }

    private static bool MatchesPath(string pattern, string path) =>
        (pattern.EndsWith("/*", StringComparison.Ordinal) && pattern.AsSpan(0, pattern.Length - 2).SequenceEqual(path)) ||
        Glob(pattern, path, questionWildcard: false);

    private static bool MatchesAuthority(string authority, Uri page)
    {
        var portStart = authority.IndexOf(':', authority.StartsWith('[') ? authority.IndexOf(']') + 1 : 0);
        var host = portStart < 0 ? authority : authority[..portStart];
        if (portStart >= 0)
        {
            var port = authority[(portStart + 1)..];
            if (port != "*" && (!int.TryParse(port, NumberStyles.None, CultureInfo.InvariantCulture, out var number) || number != page.Port))
                return false;
        }

        if (host == "*") return true;
        var subdomains = host.StartsWith("*.", StringComparison.Ordinal);
        if (subdomains) host = host[2..];
        if (Uri.CheckHostName(host) == UriHostNameType.Unknown || !Uri.TryCreate("http://" + host, UriKind.Absolute, out var origin))
            return false;

        var asked = origin.IdnHost.TrimEnd('.');
        var actual = page.IdnHost.TrimEnd('.');
        return asked.Length > 0 && (string.Equals(actual, asked, StringComparison.OrdinalIgnoreCase) ||
            subdomains && page.HostNameType == UriHostNameType.Dns && actual.EndsWith("." + asked, StringComparison.OrdinalIgnoreCase));
    }

    internal static bool Glob(string pattern, string value, bool questionWildcard)
    {
        var remaining = value.AsSpan();
        var literal = new StringBuilder();
        var index = 0;
        while (index < pattern.Length)
        {
            var maxGap = 0;
            while (index < pattern.Length && IsWildcard(pattern[index]))
                maxGap = pattern[index++] == '*' || maxGap == int.MaxValue ? int.MaxValue : maxGap + 1;

            literal.Clear();
            while (index < pattern.Length && !IsWildcard(pattern[index]))
            {
                if (questionWildcard && pattern[index] == '\\' && index + 1 < pattern.Length) index++;
                literal.Append(pattern[index++]);
            }

            var text = literal.ToString().AsSpan();
            if (index == pattern.Length)
                return remaining.Length - text.Length <= maxGap && remaining.EndsWith(text, StringComparison.Ordinal);

            var found = remaining.IndexOf(text, StringComparison.Ordinal);
            if (found < 0 || found > maxGap) return false;
            remaining = remaining[(found + text.Length)..];
        }

        return remaining.IsEmpty;

        bool IsWildcard(char value) => value == '*' || questionWildcard && value == '?';
    }
}
