namespace Search.Core;

public static class Keyword
{
    public static string Address(string typed)
    {
        var trimmed = typed.Trim();
        return trimmed.Length > 0 && !trimmed.Contains("://") && char.IsLetterOrDigit(trimmed[0]) ? "https://" + trimmed : trimmed;
    }

    public static bool Accepts(string template)
    {
        var value = template.Trim();
        var mark = value.IndexOf("%s", StringComparison.Ordinal);
        return mark > 0 && mark == value.LastIndexOf("%s", StringComparison.Ordinal) &&
            SearchEngine.Expand(value, "SEARCHWORDSGOHERE") is { } sample &&
            (sample.PathAndQuery + sample.Fragment).Contains("SEARCHWORDSGOHERE", StringComparison.Ordinal);
    }

    public static string? Problem(string word, string template, IEnumerable<KeyValuePair<string, string>> existing)
    {
        word = word.Trim();
        if (word.Length == 0) return "A word to type first, like yt";
        if (word.Any(char.IsWhiteSpace)) return "One word, with no spaces in it";
        foreach (var other in existing)
            if (other.Key.Equals(word, StringComparison.OrdinalIgnoreCase))
                return $"{other.Key} already goes to {SiteSearch.BareHost(other.Value) ?? other.Value}";
        return Accepts(Address(template)) ? null : "An http or https address with %s once, where the words go";
    }

    public static (string Template, string Words)? Match(string typed, IEnumerable<KeyValuePair<string, string>> keywords)
    {
        var index = typed.IndexOf(' ');
        if (index <= 0 || typed[(index + 1)..].Trim() is not { Length: > 0 } words) return null;
        foreach (var item in keywords)
            if (item.Key.Trim().Equals(typed[..index], StringComparison.OrdinalIgnoreCase) && Accepts(item.Value))
                return (item.Value, words);
        return null;
    }
}
