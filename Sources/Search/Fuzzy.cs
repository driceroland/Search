using System.Globalization;
using System.Text;

namespace Search.Core;

public static class Fuzzy
{
    public static string[] Words(string input) => input.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    // Ranked suggestions allow abbreviations as well as spelling slips.
    public static int Rank(IReadOnlyList<string> words, string text)
    {
        var rank = 2;
        foreach (var word in words)
        {
            if (text.Contains(word, StringComparison.OrdinalIgnoreCase)) continue;
            if (word.Length < 2 || !Search(word, text, abbreviate: true)) return -1;
            rank = 1;
        }
        return rank;
    }

    public static int? Match(IEnumerable<string> words, string text)
    {
        var rank = 1;
        foreach (var word in words)
        {
            if (text.Contains(word, StringComparison.OrdinalIgnoreCase)) continue;
            if (!Nearly(word, text)) return null;
            rank = 0;
        }
        return rank;
    }

    public static bool StartsWord(string word, string text)
    {
        if (word.Length == 0) return false;
        for (var start = 0; start <= text.Length - word.Length;)
        {
            var hit = text.IndexOf(word, start, StringComparison.OrdinalIgnoreCase);
            if (hit < 0) return false;
            if (hit == 0 || !InWord(word[0]) || !InWord(text[hit - 1])) return true;
            start = hit + 1;
        }
        return false;
    }

    private static bool InWord(char c) => c > 127 || char.IsAsciiLetterOrDigit(c);
    private static bool IsLetter(string value) => Rune.IsLetterOrDigit(Rune.GetRuneAt(value, 0));

    private static string[] Letters(string word)
    {
        // Match Swift Character boundaries, including combining marks and Hangul Jamo.
        var value = word.ToUpperInvariant();
        try { value = value.Normalize(); }
        catch (ArgumentException) { value = Encoding.UTF8.GetString(Encoding.UTF8.GetBytes(value)).Normalize(); }
        var elements = StringInfo.GetTextElementEnumerator(value);
        var result = new List<string>();
        while (elements.MoveNext()) result.Add(elements.GetTextElement());
        return result.ToArray();
    }

    public static bool Abbreviates(string typed, string word) =>
        Abbreviation<string>(Letters(typed), Letters(word));

    public static bool Nearly(string typed, string text) => Search(typed, text, abbreviate: false);

    private static bool Search(string typed, string text, bool abbreviate)
    {
        if (typed.Length == 0 || text.Length == 0 || !abbreviate && typed.Length < 4) return false;
        if (Ascii.IsValid(typed))
        {
            if (!text.Contains(typed[..1], StringComparison.OrdinalIgnoreCase)) return false;
            return Search<char>(typed.ToUpperInvariant(), text.ToUpperInvariant(), InWord, abbreviate);
        }
        return Search<string>(Letters(typed), Letters(text), IsLetter, abbreviate);
    }

    private static bool Search<T>(ReadOnlySpan<T> typed, ReadOnlySpan<T> text, Func<T, bool> inWord, bool abbreviate)
        where T : IEquatable<T>
    {
        var allowed = typed.Length < 4 ? 0 : typed.Length < 8 ? 1 : 2;
        if (typed.IsEmpty || allowed == 0 && !abbreviate) return false;
        var width = typed.Length + allowed + 1;
        int[]? storage = null;
        for (var position = 0; position < text.Length;)
        {
            if (!inWord(text[position])) { position++; continue; }
            var start = position;
            while (position < text.Length && inWord(text[position])) position++;
            var word = text[start..position];
            if (abbreviate && Abbreviation(typed, word)) return true;
            if (allowed == 0 || word.Length < typed.Length - allowed ||
                !word[0].Equals(typed[0]) && !(word[0].Equals(typed[1]) && word[1].Equals(typed[0]))) continue;
            storage ??= new int[checked(width * 3)];
            if (WithinDistance(typed, word[..Math.Min(width - 1, word.Length)], allowed, storage)) return true;
        }
        return false;
    }

    private static bool Abbreviation<T>(ReadOnlySpan<T> typed, ReadOnlySpan<T> word) where T : IEquatable<T>
    {
        if (typed.IsEmpty || typed.Length > word.Length || !typed[0].Equals(word[0])) return false;
        var index = 1;
        for (var i = 1; i < word.Length && index < typed.Length; i++)
            if (typed[index].Equals(word[i])) index++;
        return index == typed.Length;
    }

    private static bool WithinDistance<T>(ReadOnlySpan<T> typed, ReadOnlySpan<T> word, int allowed, Span<int> storage)
        where T : IEquatable<T>
    {
        var width = storage.Length / 3;
        var earlier = storage[..width];
        var previous = storage.Slice(width, width);
        var row = storage[(2 * width)..];
        for (var j = 0; j <= word.Length; j++) previous[j] = j;
        for (var i = 1; i <= typed.Length; i++)
        {
            var low = Math.Max(1, i - allowed);
            var high = Math.Min(word.Length, i + allowed);
            var least = row[0] = i;
            // Keep the reused rows outside the active diagonal from affecting this word.
            if (low > 1) row[low - 1] = allowed + 1;
            if (high < word.Length) row[high + 1] = allowed + 1;
            for (var j = low; j <= high; j++)
            {
                var value = Math.Min(Math.Min(row[j - 1], previous[j]) + 1,
                    previous[j - 1] + (typed[i - 1].Equals(word[j - 1]) ? 0 : 1));
                if (i > 1 && j > 1 && typed[i - 1].Equals(word[j - 2]) && typed[i - 2].Equals(word[j - 1]))
                    value = Math.Min(value, earlier[j - 2] + 1);
                row[j] = value;
                least = Math.Min(least, value);
            }
            if (least > allowed) return false;
            var oldest = earlier;
            earlier = previous;
            previous = row;
            row = oldest;
        }
        for (var j = typed.Length - allowed; j <= word.Length; j++)
            if (previous[j] <= allowed) return true;
        return false;
    }
}
