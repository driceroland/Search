// Generated from Tests/SearchTests/ApplePasswordsOfferTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ApplePasswordsOfferTests
{
    private string suite = "";

    private UserDefaults store;

    [global::Xunit.Fact]
    public void testOfferedOnAnHttpsPageWithNothingKept()
    {
        var offer = new ApplePasswordsOffer(store: store);
        ((Action)(() => { var __swiftActual1 = offer.site(@for: field(), person); var __swiftExpected1 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = offer.site(@for: field(frame: "login.example.com"), person); var __swiftExpected2 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testNeverWhereItMustNotBe()
    {
        var offer = new ApplePasswordsOffer(store: store);
        global::Xunit.Assert.True((offer.site(@for: field(kept: 1), person)) is null, "an account of Search's own for the site");
        global::Xunit.Assert.True((offer.site(@for: field(privateTab: true), person)) is null, "a private tab");
        global::Xunit.Assert.True((offer.site(@for: field(new URL(@string: "http://accounts.example.com/login")), person)) is null, "http");
        global::Xunit.Assert.True((offer.site(@for: field(frame: "auth.other.test"), person)) is null, "a frame of another site");
        global::Xunit.Assert.True((offer.site(@for: field(passwords: false), person)) is null, "a box for passkeys alone");
        global::Xunit.Assert.Null(offer.site(@for: field(new URL(@string: "file:///tmp/login.html")), person));
        global::Xunit.Assert.Null(offer.site(@for: field(new URL(@string: "chrome-extension://abc/popup.html")), person));
        var settings = person;
        settings.appleOn = true;
        global::Xunit.Assert.True((offer.site(@for: field(), settings)) is null, "already on");
        settings = person;
        settings.fills = false;
        global::Xunit.Assert.True((offer.site(@for: field(), settings)) is null, "filling turned off");
        settings = person;
        settings.helper = false;
        global::Xunit.Assert.True((offer.site(@for: field(), settings)) is null, "no helper on this Mac (or macOS before 15.4)");
        global::Xunit.Assert.True((offer.offered.isEmpty), "asking writes nothing down");
    }

    [global::Xunit.Fact]
    public void testNeverInATestRunUnlessTheBenchAsks()
    {
        var offer = new ApplePasswordsOffer(store: store);
        var settings = person;
        settings.testRun = true;
        global::Xunit.Assert.Null(offer.site(@for: field(), settings));
        settings.benchAsks = true;
        ((Action)(() => { var __swiftActual3 = offer.site(@for: field(), settings); var __swiftExpected3 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testOncePerSite()
    {
        var offer = new ApplePasswordsOffer(store: store);
        offer.shown(on: "example.com");
        global::Xunit.Assert.Null(offer.site(@for: field(), person));
        global::Xunit.Assert.True((offer.site(@for: field(new URL(@string: "https://www.example.com/")), person)) is null, "the same site, another host");
        ((Action)(() => { var __swiftActual4 = offer.site(@for: field(new URL(@string: "https://bank.test/")), person); var __swiftExpected4 = "bank.test"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testTwiceUnansweredAndItStops()
    {
        var offer = new ApplePasswordsOffer(store: store);
        offer.unanswered();
        global::Xunit.Assert.False(offer.retired);
        ((Action)(() => { var __swiftActual5 = offer.site(@for: field(), person); var __swiftExpected5 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        offer.unanswered();
        global::Xunit.Assert.True(offer.retired);
        global::Xunit.Assert.Null(offer.site(@for: field(new URL(@string: "https://bank.test/")), person));
    }

    [global::Xunit.Fact]
    public void testTheCrossStopsItAtOnce()
    {
        var offer = new ApplePasswordsOffer(store: store);
        offer.dismissed();
        global::Xunit.Assert.True(offer.retired);
        global::Xunit.Assert.Null(offer.site(@for: field(), person));
        offer.forget();
        ((Action)(() => { var __swiftActual6 = offer.site(@for: field(), person); var __swiftExpected6 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    private Browser browser()
    {
        var browser = new Browser(@record: new WindowRecord());
        browser.applePasswordsOffer = new ApplePasswordsOffer(store: store);
        var link = new StandInLink();
        browser.applePasswords = new ApplePasswords(makeLink: () => link);
        browser.applePasswords.standIn = link;
        return browser;
    }

    [global::Xunit.Fact]
    public void testAClickTooSoonIsNotAChoice()
    {
        var browser = browser();
        try
        {
            browser.prefs.applePasswords = false;
            browser.testOffer(on: Guid.NewGuid(), site: "example.com", age: 0);
            browser.useApplePasswords();
            browser.neverOfferApplePasswords();
            global::Xunit.Assert.NotNull(browser.suggesting?.appleOffer);
            global::Xunit.Assert.False(browser.prefs.applePasswords);
            global::Xunit.Assert.False(browser.applePasswordsOffer.retired);
        }
        finally
        {
            browser.closeAll();
            browser.prefs.applePasswords = false;
        }
    }

    [global::Xunit.Fact]
    public void testLeftUnansweredIsCounted()
    {
        var browser = browser();
        try
        {
            browser.testOffer(on: Guid.NewGuid(), site: "example.com");
            browser.testOffer(on: null);
            ((Action)(() => { var __swiftActual10 = store.integer(forKey: ApplePasswordsOffer.unansweredKey); var __swiftExpected10 = 1; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
            browser.testOffer(on: Guid.NewGuid(), site: "bank.test");
            browser.testOffer(on: null);
            global::Xunit.Assert.True(browser.applePasswordsOffer.retired);
            global::Xunit.Assert.Null(browser.applePasswordsOffer.site(@for: field(new URL(@string: "https://third.test/")), person));
            ((Action)(() => { var __swiftActual11 = browser.applePasswordsOffer.offered; var __swiftExpected11 = new[] { "bank.test", "example.com" }; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        }
        finally
        {
            browser.closeAll();
        }
    }
}
