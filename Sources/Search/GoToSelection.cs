namespace Search.Core;

/// <summary>Extract one unambiguous web address from the page's selected text.</summary>
public static class SelectedAddress
{
    private const string Open = "([<{\"'“‘«";
    private const string Close = ")]>}\"'”’»";

    public static Uri? Url(string? selection)
    {
        if (selection?.Trim() is not { Length: > 0 and <= 2048 } text) return null;
        var lines = text.Split(['\r', '\n', '\u2028', '\u2029'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        if (lines.All(line => !line.Any(char.IsWhiteSpace)) && Web(Trim(string.Concat(lines))) is { } whole)
            return whole;

        Uri? result = null;
        foreach (var token in text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
        {
            var word = Trim(token);
            if (Web(word) is not { } address) continue;
            // In prose an arbitrary dotted token (Node.js, version numbers) is
            // not enough. Use Search's offline suffix list for bare domains.
            var host = address.IdnHost;
            if (!word.Contains("://") && host != "localhost" &&
                !(address.HostNameType == UriHostNameType.IPv4 && word.Split('/', ':')[0].Split('.').Length == 4) &&
                !Registrable.PublicSuffix(host[(host.LastIndexOf('.') + 1)..])) continue;
            if (result != null && result.AbsoluteUri != address.AbsoluteUri) return null;
            result = address;
        }
        return result;
    }

    private static Uri? Web(string text) => Address.Pasted(text) is { Host.Length: > 0, UserInfo.Length: 0 } address
        ? address : null;

    private static string Trim(string word)
    {
        var span = word.AsSpan();
        while (!span.IsEmpty)
        {
            var left = Open.IndexOf(span[0]);
            var right = Close.IndexOf(span[^1]);
            if (left >= 0 && left == right && span.Length > 1) span = span[1..^1];
            else if (".,;:!?".Contains(span[^1]) || right >= 0 && Unpaired(span, Close[right], Open[right]))
                span = span[..^1];
            else if (left >= 0 && Unpaired(span, Open[left], Close[left])) span = span[1..];
            else break;
        }
        return span.ToString();

        static bool Unpaired(ReadOnlySpan<char> s, char mark, char partner) =>
            mark == partner ? s.Count(mark) % 2 != 0 : s.Count(mark) > s.Count(partner);
    }

    public static string Title(Uri address)
    {
        var shown = address.AbsoluteUri[(address.Scheme.Length + 3)..];
        if (shown.EndsWith('/') && shown.IndexOf('/') == shown.Length - 1) shown = shown[..^1];
        return "Go to " + (shown.Length > 40 ? shown[..20] + "…" + shown[^19..] : shown);
    }
}
