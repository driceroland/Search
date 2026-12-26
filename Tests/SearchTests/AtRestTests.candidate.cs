// Generated from Tests/SearchTests/AtRestTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AtRestTests
{
    [global::Xunit.Fact]
    public void testUserinfoNeverPassesForTheSite()
    {
        var trick = (rest("https://apple.com@evil.example/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual2 = trick.text; var __swiftExpected2 = "evil.example"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        var trick2 = (rest("https://accounts.google.com.evil.example/login") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual3 = trick2.name; var __swiftExpected3 = "evil.example"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = trick2.lead; var __swiftExpected4 = "accounts.google.com."; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testPortsOnlyWhenNotTheSchemesOwn()
    {
        ((Action)(() => { var __swiftActual5 = rest("https://example.com:443/")?.tail; var __swiftExpected5 = ""; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = rest("https://example.com:8443/")?.tail; var __swiftExpected6 = ":8443"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = rest("http://example.com:80/")?.tail; var __swiftExpected7 = ""; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    [global::Xunit.Fact]
    public void testAddressesStayWhole()
    {
        ((Action)(() => { var __swiftActual8 = rest("https://8.8.8.8/")?.name; var __swiftExpected8 = "8.8.8.8"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = rest("https://8.8.8.8/")?.lead; var __swiftExpected9 = ""; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }

    [global::Xunit.Fact]
    public void testMixedScriptLookalikeShowsPunycode()
    {
        var ascii = Hosts.ascii("аpple.com");
        global::Xunit.Assert.True((ascii.hasPrefix("xn--")), ascii);
        ((Action)(() => { var __swiftActual12 = Hosts.display(ascii); var __swiftExpected12 = ascii; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        var greek = Hosts.ascii("gοοgle.com");
        ((Action)(() => { var __swiftActual13 = Hosts.display(greek); var __swiftExpected13 = greek; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        var dotted = Hosts.ascii("ạpple.com");
        ((Action)(() => { var __swiftActual14 = Hosts.display(dotted); var __swiftExpected14 = dotted; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        var sub = Hosts.ascii("аррӏе.github.io");
        ((Action)(() => { var __swiftActual15 = Hosts.display(sub); var __swiftExpected15 = sub; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
    }

    [global::Xunit.Fact]
    public void testAnXnLabelThatDecodesToAsciiStaysAsWritten()
    {
        ((Action)(() => { var __swiftActual20 = Hosts.display("xn--google-.com"); var __swiftExpected20 = "xn--google-.com"; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
        ((Action)(() => { var __swiftActual21 = Hosts.display("xn--!!!.com"); var __swiftExpected21 = "xn--!!!.com"; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
    }

    [global::Xunit.Fact]
    public void testWarningsAreSaidWithTheSettingOff()
    {
        global::Xunit.Assert.True(((rest("http://example.com/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).warns), "plain http");
        global::Xunit.Assert.True(((rest("https://xn--80ak6aa92e.com/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).warns), "a Cyrillic look-alike shown as punycode");
        global::Xunit.Assert.True(((rest("https://xn--80ak6aa92e.example.com/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).warns), "a look-alike subdomain");
        global::Xunit.Assert.False((rest("https://github.com/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).warns);
        global::Xunit.Assert.False(((rest("http://localhost:3000/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).warns), "this Mac");
        global::Xunit.Assert.False(((rest("https://xn--wgv71a119e.jp/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).warns), "日本語.jp is safe to show as itself");
        global::Xunit.Assert.Null(AtRest.said(new URL(@string: "https://github.com/"), always: false));
        global::Xunit.Assert.NotNull(AtRest.said(new URL(@string: "https://github.com/"), always: true));
        global::Xunit.Assert.NotNull(AtRest.said(new URL(@string: "http://example.com/"), always: false));
        global::Xunit.Assert.Null(AtRest.said(new URL(@string: "about:blank"), always: true));
    }
}
