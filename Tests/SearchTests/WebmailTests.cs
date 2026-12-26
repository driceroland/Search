using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class WebmailTests
{
    private static MailDraft Draft(string link) => Assert.IsType<MailDraft>(MailDraft.Parse(link));

    private static Dictionary<string, string> Query(Uri link) => link.Query.TrimStart('?')
        .Split('&', StringSplitOptions.RemoveEmptyEntries).Select(field => field.Split('=', 2))
        .ToDictionary(pair => pair[0], pair => Uri.UnescapeDataString(pair[1]));

    [Fact]
    public void OnlyMailto()
    {
        Assert.Null(MailDraft.Parse("https://example.test/"));
        Assert.Null(MailDraft.Parse("mail:one@example.test"));
        Assert.Equal("one@example.test", Assert.Single(Draft("MAILTO:one@example.test").To));
        Assert.Equal("mailto:", Draft("mailto:").Mailto);
        Assert.Equal(Webmail.WindowsDefault, new Preferences().EmailLinks);
        Assert.Equal(["Your mail app", "Gmail", "Outlook.com", "Fastmail", "Proton Mail"],
            Enum.GetValues<Webmail>().Select(provider => provider.Title()));
    }

    [Fact]
    public void Recipients()
    {
        var draft = Draft("mailto:a@example.test,%20b@example.test?to=c@example.test&cc=d@example.test,e@example.test&bcc=f@example.test&CC=g@example.test");
        Assert.Equal(["a@example.test", "b@example.test", "c@example.test"], draft.To);
        Assert.Equal(["d@example.test", "e@example.test", "g@example.test"], draft.Cc);
        Assert.Equal("f@example.test", Assert.Single(draft.Bcc));
        Assert.Equal(draft.Mailto, Draft(draft.SystemLink()!.OriginalString).Mailto);
    }

    [Fact]
    public void PlusIsAPlus()
    {
        var draft = Draft("mailto:user+tag@example.test?subject=1+1%3D2");
        Assert.Equal("user+tag@example.test", Assert.Single(draft.To));
        Assert.Equal("1+1=2", draft.Subject);
    }

    [Fact]
    public void EncodedAndUnicode()
    {
        var draft = Draft("mailto:%E5%BC%A0@example.test?subject=Caf%C3%A9%20%26%20cr%C3%A8me%20%F0%9F%8E%89&body=a%26b%3Dc%23d%3Fe%25");
        Assert.Equal("张@example.test", Assert.Single(draft.To));
        Assert.Equal("Café & crème 🎉", draft.Subject);
        Assert.Equal("a&b=c#d?e%", draft.Body);
    }

    [Fact]
    public void Newlines()
    {
        var draft = Draft("mailto:a@example.test?subject=one%0D%0Atwo&body=line%201%0D%0Aline%202%0Aline%203");
        Assert.Equal("one two", draft.Subject);
        Assert.Equal("line 1\nline 2\nline 3", draft.Body);
        Assert.EndsWith("body=line%201%0D%0Aline%202%0D%0Aline%203", draft.Mailto);
    }

    [Fact]
    public void FirstSubjectAndBadEncoding()
    {
        var draft = Draft("mailto:a@example.test?subject=first&subject=second&body=100%&body=next&x-other=1");
        Assert.Equal("first", draft.Subject);
        Assert.Equal("100%", draft.Body);
        Assert.Equal("keep%20all%C3%28", Draft("mailto:?body=keep%20all%C3%28").Body);
        Assert.DoesNotContain("x-other", draft.Mailto);
    }

    [Fact]
    public void FragmentAndEmptyAddresses()
    {
        var draft = Draft("mailto:,a@example.test,,?cc=#ignored");
        Assert.Equal("a@example.test", Assert.Single(draft.To));
        Assert.Empty(draft.Cc);
        Assert.Equal("a#b", Draft("mailto:?subject=a%23b#x").Subject);
    }

    [Fact]
    public void ControlCharactersDropAnAddress()
    {
        var draft = Draft("mailto:a@example.test%0D%0ABcc:other@example.test?cc=one%00two&bcc=left%0Aright");
        Assert.Empty(draft.To);
        Assert.Empty(draft.Cc);
        Assert.Empty(draft.Bcc);
    }

    [Fact]
    public void RecipientAndSubjectCapsRespectWholeCharacters()
    {
        var many = string.Join(',', Enumerable.Range(0, 80).Select(n => $"p{n}@example.test"));
        var subject = string.Concat(Enumerable.Repeat("e\u0301", MailDraft.MaxSubject));
        var draft = Draft($"mailto:{many}?cc={many}&bcc={many}&subject={subject}extra");
        Assert.Equal(MailDraft.MaxRecipients, draft.To.Count);
        Assert.Equal(MailDraft.MaxRecipients, draft.Cc.Count);
        Assert.Equal(MailDraft.MaxRecipients, draft.Bcc.Count);
        Assert.Equal(subject, draft.Subject);
    }

    [Fact]
    public void Gmail()
    {
        var draft = Draft("mailto:a@example.test,user+tag@example.test?cc=c@example.test&bcc=d@example.test&subject=Hi%20%26%20bye&body=x%3Dy%0D%0Anext%20line%20%2B%20%C3%A9");
        var url = Webmail.Gmail.Compose(draft)!;
        Assert.StartsWith("https://mail.google.com/mail/?view=cm&fs=1&to=", url.AbsoluteUri);
        var query = Query(url);
        Assert.Equal("a@example.test,user+tag@example.test", query["to"]);
        Assert.Equal("c@example.test", query["cc"]);
        Assert.Equal("d@example.test", query["bcc"]);
        Assert.Equal("Hi & bye", query["su"]);
        Assert.Equal("x=y\nnext line + é", query["body"]);
        Assert.Contains("user%2Btag%40example.test", url.AbsoluteUri);
    }

    [Fact]
    public void EncodedValuesCannotStartAnotherParameter()
    {
        var draft = new MailDraft(["a@example.test&cc=other@example.test"], subject: "x&to=other@example.test#frag", body: "?body=no");
        var url = Webmail.Outlook.Compose(draft)!;
        var query = Query(url);
        Assert.Equal(["body", "subject", "to"], query.Keys.Order(StringComparer.Ordinal));
        Assert.Equal(Assert.Single(draft.To), query["to"]);
        Assert.Equal(draft.Subject, query["subject"]);
        Assert.Equal(draft.Body, query["body"]);
        Assert.Empty(url.Fragment);
    }

    [Fact]
    public void OutlookAndFastmail()
    {
        var draft = Draft("mailto:a@example.test?subject=S&body=B");
        Assert.Equal("https://outlook.live.com/mail/0/deeplink/compose?to=a%40example.test&subject=S&body=B",
            Webmail.Outlook.Compose(draft)!.AbsoluteUri);
        Assert.Equal("https://app.fastmail.com/mail/compose?to=a%40example.test&subject=S&body=B",
            Webmail.Fastmail.Compose(draft)!.AbsoluteUri);
        Assert.Equal("https://mail.google.com/mail/?view=cm&fs=1", Webmail.Gmail.Compose(new())!.AbsoluteUri);
        Assert.Null(Webmail.WindowsDefault.Compose(draft));
    }

    [Fact]
    public void Proton()
    {
        var draft = Draft("mailto:user+tag@example.test?cc=c@example.test&subject=Hi%20%26%20bye&body=a%0D%0Ab");
        var url = Webmail.Proton.Compose(draft)!;
        Assert.StartsWith("https://mail.proton.me/inbox#mailto=mailto%3A", url.AbsoluteUri);
        var inner = Uri.UnescapeDataString(url.Fragment["#mailto=".Length..]);
        Assert.Equal(draft.Mailto, inner);
        Assert.Equal("a\nb", Draft(inner).Body);
    }

    [Theory]
    [InlineData(Webmail.Gmail)]
    [InlineData(Webmail.Outlook)]
    [InlineData(Webmail.Fastmail)]
    [InlineData(Webmail.Proton)]
    public void LengthCapDoesNotSplitTheBodyInsideATextElement(Webmail provider)
    {
        var body = string.Concat(Enumerable.Repeat("e\u0301 and more text ", 2000));
        var draft = new MailDraft(["a@example.test"], subject: "S", body: body);
        var url = provider.Compose(draft)!;
        Assert.InRange(url.AbsoluteUri.Length, MailDraft.MaxLength - 200, MailDraft.MaxLength);
        var fitted = provider == Webmail.Proton
            ? Draft(Uri.UnescapeDataString(url.Fragment["#mailto=".Length..])).Body : Query(url)["body"];
        Assert.StartsWith(fitted, body);
        Assert.False(fitted.EndsWith('e') && body[fitted.Length] == '\u0301');
        Assert.Equal("short", Query(Webmail.Gmail.Compose(new MailDraft(body: "short"))!)["body"]);
    }

    [Fact]
    public void PrivateSourceCreatesAnOrdinaryComposeTabBesideItsPage()
    {
        var source = new Tab { Private = true, Url = "https://source.example/" };
        var other = new Tab();
        var space = new Workspace { Tabs = [source, other], ActiveId = source.Id };
        var route = Mail.Route(Webmail.Gmail, "mailto:hello@example.test", true, false, false)!;
        var opened = Mail.InsertCompose(space, source, route.Target);
        Assert.Equal([source, opened, other], space.Tabs);
        Assert.False(opened.Private);
        Assert.Null(opened.OpenedFrom);
        Assert.Equal("mail.google.com", new Uri(opened.Url).Host);
    }

    [Fact]
    public void ScriptedDraftRequiresApprovalAndAnExternalLinkCannotLoopToSearch()
    {
        const string address = "mailto:example@example.test";
        Assert.Null(Mail.Route(Webmail.Gmail, "https://example.test/", true, false, false));
        Assert.True(Mail.Route(Webmail.Gmail, address, false, false, false)!.Confirm);
        Assert.False(Mail.Route(Webmail.Gmail, address, true, false, false)!.Confirm);
        Assert.True(Mail.Route(Webmail.WindowsDefault, address, true, false, false)!.Confirm);
        var external = Mail.Route(Webmail.WindowsDefault, address, false, true, true)!;
        Assert.Equal(MailDelivery.PickApp, external.Delivery);
        Assert.False(external.Confirm);
        Assert.Equal("mailto", external.Target.Scheme);
        Assert.Null(Mail.Route(Webmail.Gmail, "mailto:" + new string('a', MailDraft.MaxLength), true, false, false));
    }
}
