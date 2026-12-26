using System.Globalization;
using System.Text;

namespace Search.Core;

/// <summary>The fields Search supports from RFC 6068. All values here are decoded text.</summary>
public sealed class MailDraft
{
    public const int MaxRecipients = 50;
    public const int MaxSubject = 500;
    public const int MaxLength = 8000;
    private static readonly UTF8Encoding Utf8 = new(false, true);

    public IReadOnlyList<string> To { get; }
    public IReadOnlyList<string> Cc { get; }
    public IReadOnlyList<string> Bcc { get; }
    public string Subject { get; }
    public string Body { get; }

    public MailDraft(IEnumerable<string>? to = null, IEnumerable<string>? cc = null, IEnumerable<string>? bcc = null,
        string subject = "", string body = "")
    {
        To = Addresses(to ?? []).ToArray();
        Cc = Addresses(cc ?? []).ToArray();
        Bcc = Addresses(bcc ?? []).ToArray();
        Subject = Prefix(subject.ReplaceLineEndings(" "), MaxSubject);
        Body = body.Replace("\r\n", "\n").Replace('\r', '\n');
    }

    private static IEnumerable<string> Addresses(IEnumerable<string> values) =>
        values.Select(value => value.Trim()).Where(value => value.Length > 0 &&
            value.All(c => !char.IsControl(c) && char.GetUnicodeCategory(c) != UnicodeCategory.Format))
            .Take(MaxRecipients);

    private static string Prefix(string text, int limit)
    {
        if (text.Length <= limit) return text;
        var elements = StringInfo.GetTextElementEnumerator(text);
        while (elements.MoveNext())
            if (limit-- == 0) return text[..elements.ElementIndex];
        return text;
    }

    public static bool IsMailto(string? text) => text?.StartsWith("mailto:", StringComparison.OrdinalIgnoreCase) == true;

    public static MailDraft? Parse(string? text)
    {
        if (!IsMailto(text)) return null;
        var parts = text![7..].Split('#', 2)[0].Split('?', 2);
        var to = new List<string>();
        var cc = new List<string>();
        var bcc = new List<string>();
        string? subject = null, body = null;
        static void Append(List<string> addresses, string raw)
        {
            if (addresses.Count >= MaxRecipients) return;
            addresses.AddRange(Addresses(Decode(raw).Split(',')).Take(MaxRecipients - addresses.Count));
        }
        Append(to, parts[0]);
        if (parts.Length > 1)
        {
            foreach (var field in parts[1].Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                var pair = field.Split('=', 2);
                var value = pair.Length > 1 ? pair[1] : "";
                switch (Decode(pair[0]).ToLowerInvariant())
                {
                    case "to": Append(to, value); break;
                    case "cc": Append(cc, value); break;
                    case "bcc": Append(bcc, value); break;
                    case "subject": subject ??= Decode(value); break;
                    case "body": body ??= Decode(value); break;
                }
            }
        }
        return new MailDraft(to, cc, bcc, subject ?? "", body ?? "");
    }

    // Decode UTF-8 once, without form-url-encoding's plus-to-space conversion. Keep the
    // complete original field if even one escape is malformed, as Search does on macOS.
    private static string Decode(string raw)
    {
        if (!raw.Contains('%')) return raw;
        var bytes = Utf8.GetBytes(raw);
        int next = 0;
        for (int i = 0; i < bytes.Length; i++)
        {
            if (bytes[i] != '%') bytes[next++] = bytes[i];
            else
            {
                if (i + 2 >= bytes.Length || !byte.TryParse(bytes.AsSpan(i + 1, 2), NumberStyles.AllowHexSpecifier,
                        CultureInfo.InvariantCulture, out var value)) return raw;
                bytes[next++] = value;
                i += 2;
            }
        }
        try { return Utf8.GetString(bytes, 0, next); }
        catch (DecoderFallbackException) { return raw; }
    }

    private static string Recipients(IReadOnlyList<string> addresses) =>
        Uri.EscapeDataString(string.Join(',', addresses)).Replace("%40", "@").Replace("%2C", ",").Replace("%2B", "+");

    public string Mailto => MailtoWithBody(Body);

    internal string MailtoWithBody(string body, bool toInQuery = false)
    {
        var fields = new List<string>();
        if (toInQuery && To.Count != 0) fields.Add("to=" + Uri.EscapeDataString(string.Join(',', To)));
        if (Cc.Count != 0) fields.Add("cc=" + Recipients(Cc));
        if (Bcc.Count != 0) fields.Add("bcc=" + Recipients(Bcc));
        if (Subject.Length != 0) fields.Add("subject=" + Uri.EscapeDataString(Subject));
        if (body.Length != 0) fields.Add("body=" + Uri.EscapeDataString(body.Replace("\n", "\r\n")));
        return "mailto:" + (toInQuery ? "" : Recipients(To)) + (fields.Count == 0 ? "" : "?" + string.Join('&', fields));
    }

    // All supported destinations are ASCII after escaping. Fit the encoded address, including
    // Proton Mail's second round of percent-encoding, without cutting inside a grapheme.
    internal Uri? Fit(Func<string, string> build)
    {
        var best = build("");
        if (best.Length > MaxLength) return null;
        if (Body.Length != 0)
        {
            var offsets = StringInfo.ParseCombiningCharacters(Prefix(Body, MaxLength + 1));
            int low = 1, high = Math.Min(offsets.Length, MaxLength);
            while (low <= high)
            {
                var mid = (low + high) / 2;
                var trial = build(mid == offsets.Length ? Body : Body[..offsets[mid]]);
                if (trial.Length > MaxLength) high = mid - 1;
                else { best = trial; low = mid + 1; }
            }
        }
        return Uri.TryCreate(best, UriKind.Absolute, out var url) ? url : null;
    }

    public Uri? SystemLink() =>
        Fit(body => MailtoWithBody(body)) ?? Fit(body => MailtoWithBody(body, toInQuery: true));
}

public enum MailDelivery { Compose, SystemApp, PickApp }

public sealed record MailRoute(MailDelivery Delivery, Uri Target, bool Confirm);

public static class Mail
{
    public static string Title(this Webmail provider) => provider switch
    {
        Webmail.Gmail => "Gmail",
        Webmail.Outlook => "Outlook.com",
        Webmail.Fastmail => "Fastmail",
        Webmail.Proton => "Proton Mail",
        _ => "Your mail app"
    };

    public static Uri? Compose(this Webmail provider, MailDraft draft)
    {
        if (provider == Webmail.Proton)
            return draft.Fit(body => "https://mail.proton.me/inbox#mailto=" + Uri.EscapeDataString(draft.MailtoWithBody(body)));
        var address = provider switch
        {
            Webmail.Gmail => "https://mail.google.com/mail/?view=cm&fs=1",
            Webmail.Outlook => "https://outlook.live.com/mail/0/deeplink/compose",
            Webmail.Fastmail => "https://app.fastmail.com/mail/compose",
            _ => null
        };
        if (address == null) return null;
        void Add(string name, string value)
        {
            if (value.Length > 0) address += (address.Contains('?') ? "&" : "?") + name + "=" + Uri.EscapeDataString(value);
        }
        Add("to", string.Join(',', draft.To));
        Add("cc", string.Join(',', draft.Cc));
        Add("bcc", string.Join(',', draft.Bcc));
        Add(provider == Webmail.Gmail ? "su" : "subject", draft.Subject);
        var bodyPrefix = address.Contains('?') ? "&body=" : "?body=";
        return draft.Fit(body => body.Length == 0 ? address : address + bodyPrefix + Uri.EscapeDataString(body));
    }

    public static MailRoute? Route(Webmail provider, string raw, bool userInitiated, bool external, bool pickApplication)
    {
        if (MailDraft.Parse(raw) is not { } draft) return null;
        if (provider != Webmail.WindowsDefault)
            return provider.Compose(draft) is { } compose
                ? new MailRoute(MailDelivery.Compose, compose, !external && !userInitiated) : null;
        return draft.SystemLink() is { } native
            ? new MailRoute(pickApplication ? MailDelivery.PickApp : MailDelivery.SystemApp, native, !external) : null;
    }

    /// <summary>Insert beside a page or its split, keeping signed-in compose pages outside private tabs.</summary>
    public static Tab InsertCompose(Workspace space, Tab source, Uri compose)
    {
        if (!space.Tabs.Contains(source)) throw new ArgumentException("The tab belongs to another space.", nameof(source));
        var split = space.Splits.Find(pair => pair.Contains(source.Id));
        var index = source.IsPin ? space.Tabs.FindLastIndex(tab => tab.IsPin) + 1 :
            split != null ? space.Tabs.FindLastIndex(tab => split.Contains(tab.Id)) + 1 : space.Tabs.IndexOf(source) + 1;
        var result = new Tab
        {
            Url = compose.AbsoluteUri, GroupId = source.IsPin || source.Private ? null : source.GroupId,
            OpenedFrom = source.Private ? null : source.Id
        };
        space.Tabs.Insert(index, result);
        return result;
    }
}
