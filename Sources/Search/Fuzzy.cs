namespace Search.Core;

public static class Fuzzy
{
    private static readonly char[] Boundaries = [' ', '-', '_', '.', ':', '/', '\\', '?', '&', '=', '(', ')', '[', ']', '+'];

    public static string[] Words(string input) => input.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    public static int Rank(IReadOnlyList<string> words, string text)
    {
        var rank = 2;
        string[]? candidates = null;
        foreach (var word in words)
        {
            if (text.Contains(word, StringComparison.OrdinalIgnoreCase)) continue;
            if (word.Length is < 2 or > 64) return -1;
            candidates ??= text.Split(Boundaries, StringSplitOptions.RemoveEmptyEntries);
            if (!candidates.Any(candidate => Abbreviates(word, candidate) || Nearly(word, candidate)))
                return -1;
            rank = 1;
        }
        return rank;
    }

    private static bool Abbreviates(string typed, string word)
    {
        if (typed.Length >= word.Length || !Same(typed[0], word[0])) return false;
        var index = 1;
        for (var position = 1; position < word.Length; position++)
            if (Same(typed[index], word[position]) && ++index == typed.Length) return true;
        return false;
    }

    private static bool Nearly(string typed, string word)
    {
        if (typed.Length < 4 || word.Length < 2) return false;
        var allowed = typed.Length < 8 ? 1 : 2;
        if (word.Length < typed.Length - allowed ||
            !(Same(word[0], typed[0]) || Same(word[0], typed[1]) && Same(word[1], typed[0]))) return false;
        var length = Math.Min(typed.Length + allowed, word.Length);
        Span<int> earlier = stackalloc int[length + 1];
        Span<int> previous = stackalloc int[length + 1];
        Span<int> row = stackalloc int[length + 1];
        for (var column = 0; column <= length; column++) previous[column] = column;
        for (var line = 1; line <= typed.Length; line++)
        {
            row[0] = line;
            for (var column = 1; column <= length; column++)
            {
                var value = Math.Min(Math.Min(row[column - 1], previous[column]) + 1,
                    previous[column - 1] + (Same(typed[line - 1], word[column - 1]) ? 0 : 1));
                if (line > 1 && column > 1 && Same(typed[line - 1], word[column - 2]) && Same(typed[line - 2], word[column - 1]))
                    value = Math.Min(value, earlier[column - 2] + 1);
                row[column] = value;
            }
            var oldest = earlier;
            earlier = previous;
            previous = row;
            row = oldest;
        }
        for (var column = typed.Length - allowed; column <= length; column++)
            if (previous[column] <= allowed) return true;
        return false;
    }

    private static bool Same(char a, char b) => char.ToUpperInvariant(a) == char.ToUpperInvariant(b);
}
