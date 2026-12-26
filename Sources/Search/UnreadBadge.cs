namespace Search.Core;

public static class Unread
{
    private static readonly HashSet<string> MailHosts = new(StringComparer.OrdinalIgnoreCase)
    {
        "mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com",
        "mail.proton.me", "app.fastmail.com", "mail.yahoo.com", "mail.zoho.com", "app.hey.com"
    };

    public static string? Count(string? title)
    {
        var text = title.AsSpan().Trim(" \t\u00a0\u202f");
        if (text.IsEmpty || text[0] != '(' || text.IndexOf(')') is not (> 0)) return null;
        var digits = text[1..text.IndexOf(')')].Trim(" \t\u00a0\u202f");
        var more = !digits.IsEmpty && digits[^1] == '+';
        if (more) digits = digits[..^1];
        if (digits.Length is < 1 or > 5) return null;
        var number = 0;
        foreach (var digit in digits)
        {
            if (!char.IsAsciiDigit(digit)) return null;
            number = number * 10 + digit - '0';
        }
        return number switch
        {
            0 => null,
            > 99 => "99+",
            _ => number.ToString(System.Globalization.CultureInfo.InvariantCulture) + (more ? "+" : "")
        };
    }

    public static string? Glance(string? title, string? host)
    {
        if (Count(title) is { } count) return count;
        if (title is null || host is null || !MailHosts.Contains(host)) return null;
        var mailbox = title.Split([" - ", " – "], 2, StringSplitOptions.None)[0];
        var open = mailbox.IndexOf('(');
        if (open < 0) return null;
        return Count(mailbox[open..].Replace(",", "").Replace(".", "").Replace("\u202f", "").Replace(" ", ""));
    }
}
