// Generated from Sources/Search/Webmail.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum Webmail
{
    none,
    gmail,
    outlook,
    fastmail,
    proton,
}

internal static class WebmailRawValues
{
    public static string RawValue(Webmail value) => value switch
    {
        Webmail.none => "none",
        Webmail.gmail => "gmail",
        Webmail.outlook => "outlook",
        Webmail.fastmail => "fastmail",
        Webmail.proton => "proton",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct MailDraft
{
    public List<string> to = new List<string> {  };

    public List<string> cc = new List<string> {  };

    public List<string> bcc = new List<string> {  };

    public string subject = "";

    public string body = "";

    public static readonly long maxRecipients = 50;

    public static readonly long maxSubject = 500;

    public static readonly long maxLength = 8000;

    public MailDraft(List<string> to = new List<string> {  }, List<string> cc = new List<string> {  }, List<string> bcc = new List<string> {  }, string subject = "", string body = "")
    {
        this.to = to;
        this.cc = cc;
        this.bcc = bcc;
        this.subject = subject;
        this.body = body;
    }

    public string mailto
    {
        get
        {
            List<string> fields = new List<string> {  };
            if ((!cc.isEmpty))
            {
                fields.append(("cc=" + MailDraft.encode)(cc.joined(separator: ","), keeping: "@,+"));
            }
            if ((!bcc.isEmpty))
            {
                fields.append(("bcc=" + MailDraft.encode)(bcc.joined(separator: ","), keeping: "@,+"));
            }
            if ((!subject.isEmpty))
            {
                fields.append(("subject=" + MailDraft.encode)(subject));
            }
            if ((!body.isEmpty))
            {
                fields.append(("body=" + MailDraft.encode)(body.replacingOccurrences(of: "\n", with: "\r\n")));
            }
            return (("mailto:" + MailDraft.encode)(to.joined(separator: ","), keeping: "@,+") + ((fields.isEmpty ? "" : ("?" + fields.joined)(separator: "&"))));
        }
    }

    public static string decode(string text)
    {
        return (text.removingPercentEncoding ?? text);
    }

    public static string encode(string text, string keeping = "")
    {
        var allowed = new CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~");
        allowed.insert(charactersIn: keeping);
        return (text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "");
    }
}

internal static class Mail
{
    public static List<string> seen = new List<string> {  };

    public static Webmail webmail
    {
        get
        {
            return Shared.prefs.webmail;
        }
    }

    public static void becomeDefault(Action<bool> done)
    {
        if (!((!Store.testing)))
        {
            done(false);
            return;
        }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "mailto", (error) => DispatchQueue.main.async(() => MainActor.assumeIsolated(() => done((error == null)))));
    }

    private static string name(Uri of)
    {
        return FileManager.@default.displayName(atPath: of.path).replacingOccurrences(of: ".app", with: "");
    }
}

partial class Browser
{
    public void openCompose(Uri compose, Tab? beside)
    {
        if (Store.testing)
        {
            Mail.seen.append(("page: " + compose.absoluteString));
        }
        if (privateWindow)
        {
            Browsers.regularWindow(profile: profileID, foreground: true).open(compose, foreground: true);
            return;
        }
        if (websitePopup)
        {
            Browsers.ensureWindow().openCompose(compose, beside: null);
            return;
        }
        open(compose, foreground: true, from: ((beside?.shy == true) ? null : beside), link: true);
    }
}
