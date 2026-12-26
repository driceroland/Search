// Generated from Tests/SearchTests/AgentControlTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AgentControlTests
{
    [global::Xunit.Fact]
    public void testOnlyTheWeb()
    {
        ((Action)(() => { var __swiftActual1 = AgentRules.address("https://example.com/a?b=1")?.absoluteString; var __swiftExpected1 = "https://example.com/a?b=1"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = AgentRules.address("http://127.0.0.1:8080/")?.host; var __swiftExpected2 = "127.0.0.1"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = AgentRules.address("example.com")?.absoluteString; var __swiftExpected3 = "https://example.com"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        foreach (var refused in new[] { "file:///etc/passwd", "search://settings", "search://passwords", "javascript:alert(1)", "data:text/html,hi", "about:blank", "webkit-extension://abc/popup.html", "chrome-extension://abc/x", "mailto:a@b.c", "tel:123", "ftp://example.com/", "https://user:pass@example.com/", "https://", "", "two words", "FILE:///tmp" })
        {
            global::Xunit.Assert.True((AgentRules.address(refused)) is null, refused);
        }
        global::Xunit.Assert.Null(AgentRules.address((InternalPage.scheme + "://settings")));
    }

    [global::Xunit.Fact]
    public void testNoControlCharacters()
    {
        global::Xunit.Assert.True(AgentRules.typeable("Ada\tLovelace\nline two"));
        global::Xunit.Assert.False(AgentRules.typeable("\u000b"));
        global::Xunit.Assert.False(AgentRules.typeable("x\u0019"));
        global::Xunit.Assert.False(AgentRules.typeable("\u001b"));
        global::Xunit.Assert.Null(AgentRules.key("\u000b"));
        global::Xunit.Assert.Null(AgentRules.key("shift+\u0019"));
    }

    [global::Xunit.Fact]
    public void testClientNames()
    {
        ((Action)(() => { var __swiftActual8 = AgentRules.clientName("Claude Code"); var __swiftExpected8 = "Claude Code"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = AgentRules.clientName("“Search” wants\nto"); var __swiftExpected9 = "Search wantsto"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = AgentRules.clientName(""); var __swiftExpected10 = "A program"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = AgentRules.clientName(null); var __swiftExpected11 = "A program"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = AgentRules.clientName(new String(repeating: "x", count: 200)).count; var __swiftExpected12 = 40; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testOutlineLinksKeepSecretsOut()
    {
        ((Action)(() => { var __swiftActual14 = AgentControl.scrubbedLinks("[p1.s1.e3] link \"Back\" → /done?name=Ada&pw=hunter2"); var __swiftExpected14 = "[p1.s1.e3] link \"Back\" → /done?name=Ada&pw=redacted"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        ((Action)(() => { var __swiftActual15 = AgentControl.scrubbedLinks("link \"x\" → /cb#access_token=abc&state=1 ↓"); var __swiftExpected15 = "link \"x\" → /cb#access_token=redacted&state=1 ↓"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        ((Action)(() => { var __swiftActual16 = AgentControl.scrubbedLinks("link \"y\" → /a?token=abcdef…"); var __swiftExpected16 = "link \"y\" → /a?token=redacted…"; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        ((Action)(() => { var __swiftActual17 = AgentControl.scrubbedLinks("link \"z\" → /plain/path"); var __swiftExpected17 = "link \"z\" → /plain/path"; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        foreach (var odd in new[] { "/a%zz?pw=s3cret", "/a?pw=s3cret[", "//?pw=s3cret" })
        {
            global::Xunit.Assert.False((AgentControl.scrubbedLinks($"link \"w\" → {(odd)}").contains("s3cret")), odd);
        }
    }

    [global::Xunit.Fact]
    public void testSelectorsThatAnswerNothingSecret()
    {
        foreach (var good in new[] { "#delivery strong", "#code", ".result > a", "form#checkout input[name=email]", "ul li:nth-child(2n+1)", "li:first-child", "tr:nth-of-type(odd) td", "button:not(.ghost)", "[data-testid=\"submit\"]", "input[type=password]", "[aria-label='Close' i]", "a ~ b, c + d, *" })
        {
            global::Xunit.Assert.True((AgentRules.selector(good)), good);
        }
        foreach (var bad in new[] { "body:has(input[type=password][value^=\"hun\"])", "[id*=\"a\"]", "[name~=x]", "[aria-label*=x]", "html:has(input[name=csrf][value^=\"C\"])", "input[value^=a]", "a[href*=\"token=abc\"]", "img[src*=x]", "form[action*=x]", "meta[content]", "input:autofill", "input:placeholder-shown", "input:invalid", "input:checked", ":is(a)", ":where(a)", "a:visited", "p::first-line", "li:nth-child(2 of .x)", "input[na\\6d e=pw]", "#a\\:b", "input[type=text]:not(:placeholder-shown)", "a[href]", "x[name=\"a]\"]", "=a", "", "a\"b", new String(repeating: "a", count: 301), "li:nth-child", "a:not" })
        {
            global::Xunit.Assert.False((AgentRules.selector(bad)), bad);
        }
    }
}
