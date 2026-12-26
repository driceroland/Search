// Generated from Tests/SearchTests/WebmailTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WebmailTests
{
    [global::Xunit.Fact]
    public void testOnlyMailto()
    {
        global::Xunit.Assert.Null(new MailDraft(@string: "https://example.com"));
        global::Xunit.Assert.Null(new MailDraft(@string: "mail:a@b.c"));
        ((Action)(() => { var __swiftActual1 = new MailDraft(@string: "MAILTO:a@example.com")?.to; var __swiftExpected1 = new[] { "a@example.com" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = new MailDraft(@string: "mailto:"); var __swiftExpected2 = new MailDraft(); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testRecipients()
    {
        var d = draft("mailto:a@example.com,%20b@example.com?to=c@example.com&cc=d@example.com,e@example.com&bcc=f@example.com&CC=g@example.com");
        ((Action)(() => { var __swiftActual3 = d.to; var __swiftExpected3 = new[] { "a@example.com", "b@example.com", "c@example.com" }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = d.cc; var __swiftExpected4 = new[] { "d@example.com", "e@example.com", "g@example.com" }; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = d.bcc; var __swiftExpected5 = new[] { "f@example.com" }; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testPlusIsAPlus()
    {
        var d = draft("mailto:user+tag@example.com?subject=1+1%3D2");
        ((Action)(() => { var __swiftActual6 = d.to; var __swiftExpected6 = new[] { "user+tag@example.com" }; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = d.subject; var __swiftExpected7 = "1+1=2"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    [global::Xunit.Fact]
    public void testEncodedAndUnicode()
    {
        var d = draft("mailto:%E5%BC%A0@example.com?subject=Caf%C3%A9%20%26%20cr%C3%A8me%20%F0%9F%8E%89&body=a%26b%3Dc%23d%3Fe%25");
        ((Action)(() => { var __swiftActual8 = d.to; var __swiftExpected8 = new[] { "张@example.com" }; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = d.subject; var __swiftExpected9 = "Café & crème 🎉"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = d.body; var __swiftExpected10 = "a&b=c#d?e%"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testNewlines()
    {
        var d = draft("mailto:a@example.com?subject=one%0D%0Atwo&body=line%201%0D%0Aline%202%0Aline%203");
        ((Action)(() => { var __swiftActual11 = d.subject; var __swiftExpected11 = "one two"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = d.body; var __swiftExpected12 = "line 1\nline 2\nline 3"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testFirstSubjectAndBadEncoding()
    {
        var d = draft("mailto:a@example.com?subject=first&subject=second&body=100%&x-other=1");
        ((Action)(() => { var __swiftActual13 = d.subject; var __swiftExpected13 = "first"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        ((Action)(() => { var __swiftActual14 = d.body; var __swiftExpected14 = "100%"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
    }

    [global::Xunit.Fact]
    public void testOutlookAndFastmail()
    {
        var d = draft("mailto:a@example.com?subject=S&body=B");
        ((Action)(() => { var __swiftActual20 = Webmail.outlook.compose(d)?.absoluteString; var __swiftExpected20 = "https://outlook.live.com/mail/0/deeplink/compose?to=a%40example.com&subject=S&body=B"; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
        ((Action)(() => { var __swiftActual21 = Webmail.fastmail.compose(d)?.absoluteString; var __swiftExpected21 = "https://app.fastmail.com/mail/compose?to=a%40example.com&subject=S&body=B"; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
        ((Action)(() => { var __swiftActual22 = Webmail.gmail.compose(new MailDraft())?.absoluteString; var __swiftExpected22 = "https://mail.google.com/mail/?view=cm&fs=1"; global::Xunit.Assert.Equal(__swiftExpected22, __swiftActual22); }))();
        global::Xunit.Assert.Null(Webmail.none.compose(d));
    }
}
