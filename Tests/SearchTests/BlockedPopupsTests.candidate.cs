// Generated from Tests/SearchTests/BlockedPopupsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BlockedPopupsTests
{
    private Browser browser;

    [global::Xunit.Fact]
    public void testOnlyWebAddressesCanBeOpened()
    {
        global::Xunit.Assert.NotNull(BlockedPopups.openable(new URL(@string: "https://hark.com/a?b=1")));
        global::Xunit.Assert.NotNull(BlockedPopups.openable(new URL(@string: "http://127.0.0.1:8080/x")));
        foreach (var refused in new[] { "javascript:alert(1)", "data:text/html,hi", "blob:https://hark.com/1234", "file:///etc/hosts", "about:blank", "about:srcdoc", "ftp://example.com/", "https://" })
        {
            global::Xunit.Assert.True((BlockedPopups.openable(new URL(@string: refused))) is null, refused);
        }
        global::Xunit.Assert.Null(BlockedPopups.openable(null));
    }

    [global::Xunit.Fact]
    public void testSiteIsTheRegistrableDomainOfAWebPage()
    {
        ((Action)(() => { var __swiftActual1 = BlockedPopups.site(of: new URL(@string: "https://app.hark.com/chat")); var __swiftExpected1 = "hark.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = BlockedPopups.site(of: new URL(@string: "https://www.bbc.co.uk/")); var __swiftExpected2 = "bbc.co.uk"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = BlockedPopups.site(of: new URL(@string: "http://127.0.0.1:9000/")); var __swiftExpected3 = "127.0.0.1"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.Null(BlockedPopups.site(of: new URL(@string: "file:///Users/x/a.html")));
        global::Xunit.Assert.Null(BlockedPopups.site(of: new URL(@string: "about:blank")));
        global::Xunit.Assert.Null(BlockedPopups.site(scheme: "https", host: ""));
    }

    [global::Xunit.Fact]
    public void testSpentOnlyAfterTheInteractionHadItsWindow()
    {
        var gesture = new PopupGesture();
        global::Xunit.Assert.False(gesture.spent(now: 1));
        gesture.@record(origin: "https://a.com:443", kind: "click", now: 1);
        global::Xunit.Assert.False(gesture.spent(now: 2));
        global::Xunit.Assert.True(gesture.take(origin: "https://a.com:443", mainFrame: true, now: 2));
        global::Xunit.Assert.True(gesture.spent(now: 3));
        global::Xunit.Assert.False(gesture.spent(now: 7));
        var claimed = new PopupGesture();
        claimed.@record(origin: "https://a.com:443", kind: "click", now: 1);
        global::Xunit.Assert.Null(claimed.claim(now: 1.5));
        global::Xunit.Assert.True(claimed.spent(now: 2));
    }

    [global::Xunit.Fact]
    public void testMiddlePressGrantsOneWindowBehind()
    {
        var gesture = new PopupGesture();
        gesture.@record(origin: "https://a.com:443", kind: "middle", now: 1);
        global::Xunit.Assert.True(gesture.middle);
        global::Xunit.Assert.True(gesture.take(origin: "https://a.com:443", mainFrame: true, now: 1.2));
        global::Xunit.Assert.False(gesture.take(origin: "https://a.com:443", mainFrame: true, now: 1.3));
        gesture.@record(origin: "https://a.com:443", kind: "input", now: 2);
        global::Xunit.Assert.False(gesture.middle);
        gesture.@record(origin: "https://a.com:443", kind: "middle", now: 3);
        gesture.@record(origin: "https://a.com:443", kind: "click", now: 3.1);
        global::Xunit.Assert.True(gesture.middle);
    }

    [global::Xunit.Fact]
    public void testAlwaysAllowIsSavedFromANormalTabAndClearsTheSign()
    {
        var page = tab("https://app.hark.com/chat");
        page.noteBlocked(new URL(@string: "https://app.hark.com/answer/1"));
        ((Action)(() => { var __swiftActual4 = page.blockedPopups.count; var __swiftExpected4 = 1; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        browser.allowPopups(from: page);
        ((Action)(() => { var __swiftActual5 = browser.prefs.popupSites; var __swiftExpected5 = new[] { "hark.com" }; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = new Preferences().popupSites; var __swiftExpected6 = new[] { "hark.com" }; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.True(page.blockedPopups.isEmpty);
        browser.prefs.popupSites.remove("hark.com");
        global::Xunit.Assert.True(new Preferences().popupSites.isEmpty);
    }

    [global::Xunit.Fact]
    public void testPrivateTabAllowsOnlyForItselfAndWritesNothing()
    {
        var page = tab("https://app.hark.com/chat", privateMode: true);
        page.noteBlocked(new URL(@string: "https://app.hark.com/answer/1"));
        browser.allowPopups(from: page);
        ((Action)(() => { var __swiftActual7 = page.popupSites; var __swiftExpected7 = new[] { "hark.com" }; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        global::Xunit.Assert.True(browser.prefs.popupSites.isEmpty);
        global::Xunit.Assert.True(new Preferences().popupSites.isEmpty);
        browser.prefs.popupSites = new[] { "example.com" };
        global::Xunit.Assert.True(BlockedPopups.allows(browser.prefs.popupSites.union(tab("https://example.com", privateMode: true).popupSites), top: new URL(@string: "https://example.com"), frameScheme: "https", frameHost: "example.com"));
    }

    [global::Xunit.Fact]
    public void testOpenMakesAPlainTabAtTheAddressWithNoOpener()
    {
        var page = tab("https://app.hark.test/chat");
        page.noteBlocked(new URL(@string: "javascript:alert(1)"));
        page.noteBlocked(new URL(@string: "https://app.hark.test/answer/2"));
        var refused = page.blockedPopups[0];
        global::Xunit.Assert.Null(browser.openBlocked(refused, from: page));
        ((Action)(() => { var __swiftActual8 = page.blockedPopups.count; var __swiftExpected8 = 1; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        var opened = (browser.openBlocked(page.blockedPopups[0], from: page) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual9 = opened.address?.absoluteString; var __swiftExpected9 = "https://app.hark.test/answer/2"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        global::Xunit.Assert.Null(opened.opener);
        global::Xunit.Assert.False(opened.shy);
        ((Action)(() => { var __swiftActual10 = browser.activeID; var __swiftExpected10 = opened.id; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        global::Xunit.Assert.True(page.blockedPopups.isEmpty);
    }

    [global::Xunit.Fact]
    public void testOpenFromAPrivateTabIsPrivate()
    {
        var page = tab("https://example.test", privateMode: true);
        page.noteBlocked(new URL(@string: "https://example.test/pop"));
        var opened = (browser.openBlocked(page.blockedPopups[0], from: page) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True(opened.shy);
        global::Xunit.Assert.Null(opened.opener);
    }

    [global::Xunit.Fact]
    public void testANewPageClearsTheList()
    {
        var page = tab("https://example.com");
        page.noteBlocked(new URL(@string: "https://example.com/pop"));
        page.didCommit();
        global::Xunit.Assert.True(page.blockedPopups.isEmpty);
    }
}
