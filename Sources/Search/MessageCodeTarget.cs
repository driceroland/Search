using System.Text.RegularExpressions;

namespace Search.Core;

public static partial class MessageCodeTarget
{
    public const string Key = "passwords.messages";
    public const string MenuLabel = "Paste copied verification code";

    public static bool CanOffer(bool enabled, bool isPrivate, bool mainFrame, Uri? address) =>
        enabled && !isPrivate && mainFrame &&
        address is { IsAbsoluteUri: true, Scheme: "https", Host.Length: > 0, UserInfo.Length: 0 };

    public static string? ReadCode(string? clipboardText)
    {
        if (clipboardText is not { Length: > 0 and <= 768 }) return null;
        var text = clipboardText.Trim();
        if (text.Length == 6 && text.All(char.IsAsciiDigit)) return text;

        // A message needs an explicit verification phrase next to one unambiguous number.
        // Do not infer a code from a phone number, a URL, or a relay's origin-bound footer.
        if (text.Any(character => char.IsControl(character) && character is not ('\r' or '\n' or '\t')) ||
            text.Contains('@') || text.Contains("https://", StringComparison.OrdinalIgnoreCase) ||
            text.Contains("http://", StringComparison.OrdinalIgnoreCase)) return null;
        var numbers = CandidateNumber().Matches(text);
        if (numbers.Count != 1) return null;
        var number = numbers[0];
        return StatedCode().Matches(text).Any(match => match.Groups["code"].Index == number.Index &&
            match.Groups["code"].Length == number.Length) ? number.Value : null;
    }

    private const string Verification = "(?:verification[ \\t]+code|one[- \\t]+time[ \\t]+(?:code|passcode|password)|" +
        "(?:sign[- \\t]+in|log[- \\t]*in|authentication|SMS)[ \\t]+code|OTP)";
    private const string Number = @"(?<![\p{L}\p{N}_+#-])(?<![\p{L}\p{N}][.,:/])[0-9]{4,8}(?![\p{L}\p{N}_+-]|[.,:/][\p{L}\p{N}/])";
    private const string Sender = @"(?:[\p{L}][\p{L}0-9.'’&-]{0,20}[ \t]+){0,3}";

    [GeneratedRegex(Number, RegexOptions.CultureInvariant)]
    private static partial Regex CandidateNumber();

    [GeneratedRegex(@"\b" + Verification + @"(?:[ \t]+is\b)?(?:[ \t]*:[ \t]*|[ \t]+)(?<code>" + Number +
        @")|(?<code>" + Number + @")[ \t]+is[ \t]+(?:your[ \t]+|the[ \t]+)" + Sender + Verification + @"\b",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex StatedCode();
}
