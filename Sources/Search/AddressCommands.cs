namespace Search.Core;

public static class AddressCommands
{
    public sealed record Alias(string Id, string Title, params string[] Words);

    private static readonly Alias[] Aliases =
    [
        new("preferences", "Settings", "settings", "preferences"),
        new("view.style", "Edit Site Style…", "site style", "edit site style", "boost", "css"),
        new("newTab", "New tab", "new tab"),
        new("blankTab", "Open blank tab", "open blank tab"),
        new("private", "New private tab", "new private tab", "private tab"),
        new("newSpace", "New space", "new space"),
        new("bookmarks", "Bookmarks", "bookmarks"),
        new("history", "History", "history"),
        new("download", "Downloads", "downloads"),
        new("passwords", "Passwords", "passwords"),
        new("sidebar", "Toggle sidebar", "toggle sidebar", "sidebar")
    ];

    public static Alias? Exact(string input)
    {
        var query = input.Trim();
        return Aliases.FirstOrDefault(command => command.Words.Contains(query, StringComparer.OrdinalIgnoreCase));
    }

    public static Alias? Near(string input)
    {
        var query = input.Trim();
        if (query.Length < 3 || Exact(query) is not null || Address.TryNavigate(query, out _)) return null;
        return Aliases.FirstOrDefault(command => command.Words.Any(alias =>
                alias.StartsWith(query, StringComparison.OrdinalIgnoreCase) || Fuzzy.Words(alias).Any(word =>
                    word.StartsWith(query, StringComparison.OrdinalIgnoreCase)))) ??
            Aliases.FirstOrDefault(command => command.Words.Any(alias =>
                Fuzzy.Words(alias).Any(word => Fuzzy.Abbreviates(query, word)))) ??
            Aliases.FirstOrDefault(command => command.Words.Any(alias => Fuzzy.Nearly(query, alias)));
    }

    public static bool MatchesMenuTitle(string input, string title)
    {
        var query = input.Trim();
        if (query.Length < 3 || Address.TryNavigate(query, out _)) return false;
        var words = Fuzzy.Words(title);
        return Fuzzy.Words(query).All(term => words.Any(word => word.StartsWith(term, StringComparison.OrdinalIgnoreCase)));
    }
}
