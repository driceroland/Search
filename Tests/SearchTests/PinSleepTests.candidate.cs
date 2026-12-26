// Generated from Tests/SearchTests/PinSleepTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinSleepTests
{
    private Browser browser;

    private readonly string site = "https://pinned.example";

    private string notifying
    {
        get
        {
            return SiteNotifications.key(site);
        }
    }

    private void park(List<Tab> tabs)
    {
        browser.parked[Guid.NewGuid()] = new Parked(tabs: tabs, active: null);
    }

    [global::Xunit.Fact]
    public void testPinInTheSpaceOnScreenStaysAwake()
    {
        var here = pin(site);
        browser.prepare(here);
        browser.insert(here, at: browser.tabs.count);
        ((Action)(() => { var __swiftActual1 = browser.awake(because: here); var __swiftExpected1 = "pinned"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testPinInTheSpaceOnScreenSleepsByHand()
    {
        var here = pin(site);
        browser.prepare(here);
        browser.insert(here, at: browser.tabs.count);
        global::Xunit.Assert.Null(browser.awake(because: here, byHand: true));
        ((Action)(() => { var __swiftActual2 = browser.awake(because: here); var __swiftExpected2 = "pinned"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        Store.settings.set(true, forKey: notifying);
        ((Action)(() => { var __swiftActual3 = browser.awake(because: here, byHand: true); var __swiftExpected3 = "pinned, and its site may send notifications"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testPinInAnotherSpaceMaySleep()
    {
        var away = pin(site);
        park(new[] { away });
        global::Xunit.Assert.True((browser.awake(because: away)) is null, "Nothing should keep a parked pin awake");
    }

    [global::Xunit.Fact]
    public void testPinWhoseSiteMayNotifyStaysAwake()
    {
        var away = pin((site + "/inbox"));
        park(new[] { away });
        Store.settings.set(true, forKey: notifying);
        global::Xunit.Assert.True(browser.mayNotify(away));
        global::Xunit.Assert.NotNull(browser.awake(because: away));
        Store.settings.set(false, forKey: notifying);
        global::Xunit.Assert.Null(browser.awake(because: away));
        Store.settings.set(true, forKey: notifying);
        browser.prefs.siteNotifications = false;
        global::Xunit.Assert.False(browser.mayNotify(away));
        global::Xunit.Assert.Null(browser.awake(because: away));
    }

    [global::Xunit.Fact]
    public void testAnotherSitesPermissionDoesNotCount()
    {
        Store.settings.set(true, forKey: notifying);
        var other = pin("https://elsewhere.example");
        park(new[] { other });
        global::Xunit.Assert.Null(browser.awake(because: other));
        var port = pin("https://pinned.example:8443");
        park(new[] { port });
        global::Xunit.Assert.True((browser.awake(because: port)) is null, "Another port is another origin");
    }

    [global::Xunit.Fact]
    public void testParkedPinStillKeptAwakeByWhatItIsDoing()
    {
        var away = pin(site);
        away.noisy = true;
        park(new[] { away });
        ((Action)(() => { var __swiftActual4 = browser.awake(because: away); var __swiftExpected4 = "playing sound"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
