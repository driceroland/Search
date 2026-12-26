namespace Search.Core;

/// <summary>The unmodified page commands shown under Single-key navigation.</summary>
public static partial class ModernKeys
{
    public sealed record Binding(string[] Keys, string Title, string Command);

    private static readonly Binding[] Commands =
    [
        new(["J"], "Next tab", "nextTabBracket"),
        new(["K"], "Previous tab", "previousTabBracket"),
        new(["D"], "Close tab", "closeTab"),
        new(["V"], "Enter or leave Split View", "split"),
        new(["/", "Space"], "Open search in a new tab", "newTab")
    ];

    public static IEnumerable<Binding> Bindings(bool enabled, bool split = true, string? query = null)
    {
        if (!enabled) return [];
        var search = query?.Trim() ?? "";
        return Commands.Where(binding => (split || binding.Command != "split") &&
            (binding.Title.Contains(search, StringComparison.OrdinalIgnoreCase) ||
                binding.Keys.Any(key => key.Contains(search, StringComparison.OrdinalIgnoreCase))));
    }

    public static Binding? ForKey(string key, bool enabled, bool split = true, bool modified = false, bool repeat = false)
    {
        if (modified || repeat || !enabled) return null;
        if (key == " ") key = "space";
        return Bindings(enabled, split).FirstOrDefault(binding =>
            binding.Keys.Any(candidate => candidate.ToLowerInvariant() == key));
    }
}
