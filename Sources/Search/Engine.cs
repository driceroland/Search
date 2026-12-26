namespace Search.Core;

public sealed partial record SearchEngine(string Name, string Template, string? Suggestions = null)
{
    public static string Written(string input)
    {
        var value = input.Trim().Replace("{searchTerms}", "%s", StringComparison.Ordinal);
        return value.Length > 0 && !value.Contains("://") ? "https://" + value : value;
    }

    public static SearchEngine? Custom(string input)
    {
        var template = Written(input);
        return SiteSearch.BareHost(template) is { } host ? new SearchEngine(host, template) : null;
    }

    public Uri Search(string query) => Expand(Template, query.Trim()) ?? Expand(BuiltIn[0].Template, query.Trim())!;

    public static Uri? Expand(string? template, string input) =>
        template?.Contains("%s", StringComparison.Ordinal) == true &&
        Uri.TryCreate(template.Replace("%s", "a", StringComparison.Ordinal), UriKind.Absolute, out var first) &&
        Uri.TryCreate(template.Replace("%s", "b", StringComparison.Ordinal), UriKind.Absolute, out var second) &&
        first.Host == second.Host && first.Host.Length > 0 &&
        Uri.TryCreate(template.Replace("%s", Uri.EscapeDataString(input), StringComparison.Ordinal), UriKind.Absolute, out var url) &&
        url.Scheme is "http" or "https" && url.UserInfo.Length == 0 ? url : null;
}
