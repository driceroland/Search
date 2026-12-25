namespace Search.Core;

public static class AddressCommands
{
    public sealed record Alias(string Id, string Title, params string[] Words);

    private static readonly Alias[] Aliases =
    [
        new("preferences", "Settings", "settings", "preferences"),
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
        var terms = Fuzzy.Words(query);
        return Aliases
            .Select(command => (Command: command, Rank: command.Words.Max(alias => Fuzzy.Rank(terms, alias))))
            .Where(item => item.Rank >= 0)
            .OrderByDescending(item => item.Rank)
            .Select(item => item.Command).FirstOrDefault();
    }

    public static bool MatchesMenuTitle(string input, string title)
    {
        var query = input.Trim();
        if (query.Length < 3 || Address.TryNavigate(query, out _)) return false;
        var words = Fuzzy.Words(title);
        return Fuzzy.Words(query).All(term => words.Any(word => word.StartsWith(term, StringComparison.OrdinalIgnoreCase)));
    }
}
