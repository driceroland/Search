using System.Globalization;
using System.Text;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("translate.target")] public string TranslateTarget { get; set; } = "";
}

public enum TranslationPhase { Working, Done, Failed }

public sealed record TranslationMark(string Target, TranslationPhase Phase, string? Source = null, string? Failure = null)
{
    public string Heading => Phase switch
    {
        TranslationPhase.Working => $"Translating to {TranslationLanguage.Name(Target)}…",
        TranslationPhase.Done => $"Translated to {TranslationLanguage.Name(Target)} on this device",
        _ => Failure ?? "Search couldn't translate this page."
    };

    public string Action => Phase switch
    {
        TranslationPhase.Working => "Stop Translation",
        TranslationPhase.Done => "Show Original",
        _ => "Dismiss"
    };
}

public static class TranslationLanguage
{
    private static readonly Regex Tag = new(@"\A[a-z]{2,3}(?:[-_][a-z0-9]{2,8})*\z", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    public static string? Code(string? tag)
    {
        if (string.IsNullOrWhiteSpace(tag) || !Tag.IsMatch(tag.Trim())) return null;
        var parts = tag.Trim().ToLowerInvariant().Replace('_', '-').Split('-');
        return parts[0] switch
        {
            "und" or "zxx" => null,
            "zh" when parts.Skip(1).Any(part => part is "hans" or "cn" or "sg") => "zh-Hans",
            "zh" when parts.Skip(1).Any(part => part is "hant" or "tw" or "hk" or "mo") => "zh-Hant",
            "sr" when parts.Contains("latn") => "sr-Latn",
            "sr" when parts.Contains("cyrl") => "sr-Cyrl",
            _ => parts[0]
        };
    }

    public static bool Same(string? first, string? second)
    {
        var left = Code(first);
        var right = Code(second);
        if (left is null || right is null) return false;
        return left == right || left.Split('-')[0] == right.Split('-')[0] && (!left.Contains('-') || !right.Contains('-'));
    }

    public static string Target(string? chosen, string? system) => Code(chosen) ?? Code(system) ?? "en";

    public static string Name(string code)
    {
        try { return CultureInfo.GetCultureInfo(code).EnglishName; }
        catch (CultureNotFoundException) { return code; }
    }
}

public sealed record TranslationUnit(int Id, string[] Parts, bool[] Gaps, bool[] Fixed, string? Lang = null)
{
    public string Plain => string.Concat(Parts.Select((part, i) => (i > 0 && Gaps[i] ? " " : "") + part));
}

public sealed class TranslationBatch
{
    private static readonly Regex Marks = new(@"\[\d+\]", RegexOptions.CultureInvariant);
    private readonly Dictionary<(string Language, string Text), string> cache = new();

    public static string? Join(IReadOnlyList<string> parts, IReadOnlyList<bool> gaps)
    {
        if (parts.Count == 0 || parts.Count != gaps.Count || parts.Any(part => Marks.IsMatch(part))) return null;
        var result = new StringBuilder(parts[0]);
        for (var i = 1; i < parts.Count; i++)
        {
            if (gaps[i]) result.Append(' ');
            result.Append('[').Append(i.ToString(CultureInfo.InvariantCulture)).Append(']').Append(parts[i]);
        }
        return result.ToString();
    }

    public static string[]? Split(string text, int count)
    {
        if (count < 1) return null;
        var matches = Marks.Matches(text);
        if (matches.Count != count - 1) return null;
        var result = new string[count];
        var start = 0;
        for (var i = 0; i < matches.Count; i++)
        {
            var match = matches[i];
            if (match.Value != "[" + (i + 1).ToString(CultureInfo.InvariantCulture) + "]") return null;
            result[i] = text[start..match.Index].Trim();
            start = match.Index + match.Length;
        }
        result[^1] = text[start..].Trim();
        return result;
    }

    public async Task<Dictionary<int, string[]>> Translate(string language, IReadOnlyList<TranslationUnit> units,
        Func<string[], CancellationToken, Task<string[]>> translate, CancellationToken token)
    {
        var sentences = new Dictionary<int, string>();
        var texts = new List<string>();
        foreach (var unit in units)
        {
            if (unit.Parts.Length > 1 && Join(unit.Parts, unit.Gaps) is { } joined)
            {
                sentences.Add(unit.Id, joined);
                texts.Add(joined);
            }
            else texts.AddRange(Writable(unit));
        }
        await Fill(texts);

        var result = new Dictionary<int, string[]>();
        var fallback = new List<TranslationUnit>();
        foreach (var unit in units)
        {
            if (sentences.TryGetValue(unit.Id, out var sentence) && Split(cache[(language, sentence)], unit.Parts.Length) is { } pieces &&
                pieces.Select((piece, i) => unit.Fixed[i] || piece.Length > 0).All(kept => kept))
            {
                for (var i = 0; i < pieces.Length; i++)
                    if (unit.Fixed[i]) pieces[i] = unit.Parts[i];
                result.Add(unit.Id, pieces);
            }
            else fallback.Add(unit);
        }
        await Fill(fallback.SelectMany(Writable));
        foreach (var unit in fallback)
            result.Add(unit.Id, unit.Parts.Select((part, i) => unit.Fixed[i] ? part : cache[(language, part)]).ToArray());
        return result;

        async Task Fill(IEnumerable<string> input)
        {
            token.ThrowIfCancellationRequested();
            var pending = input.Distinct(StringComparer.Ordinal).Where(text => !cache.ContainsKey((language, text))).ToArray();
            if (pending.Length == 0) return;
            var outputs = await translate(pending, token);
            token.ThrowIfCancellationRequested();
            if (outputs.Length != pending.Length || outputs.Any(string.IsNullOrWhiteSpace))
                throw new InvalidOperationException("The on-device translator returned an incomplete translation.");
            for (var i = 0; i < outputs.Length; i++) cache.Add((language, pending[i]), outputs[i]);
        }

        static IEnumerable<string> Writable(TranslationUnit unit) => unit.Parts.Where((_, i) => !unit.Fixed[i]);
    }
}
