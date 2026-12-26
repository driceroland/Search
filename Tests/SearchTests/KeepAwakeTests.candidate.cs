// Generated from Tests/SearchTests/KeepAwakeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class KeepAwakeTests
{
    private Browser browser;

    [global::Xunit.Fact]
    public void testSleepWatchersStopOnlyWhenTheWindowIsRetired()
    {
        var timer = (browser.dozing ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var pressure = (browser.pressure ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        browser.shut = true;
        browser.sleepShut();
        global::Xunit.Assert.True(timer.isValid);
        global::Xunit.Assert.False(pressure.isCancelled);
        browser.closeAll();
        global::Xunit.Assert.False(timer.isValid);
        global::Xunit.Assert.True(pressure.isCancelled);
    }

    [global::Xunit.Fact]
    public void testOptInExactHostsAndPersistence()
    {
        var page = tab("https://EXAMPLE.com:8443/path");
        browser.keepAwake(true, @for: page);
        global::Xunit.Assert.False(browser.keepsAwake(page));
        browser.prefs.keepsSitesAwake = true;
        global::Xunit.Assert.True(browser.keepsAwake(page));
        global::Xunit.Assert.True(browser.keepsAwake(tab("http://example.com/other")));
        global::Xunit.Assert.False(browser.keepsAwake(tab("https://sub.example.com")));
        global::Xunit.Assert.False(browser.keepsAwake(tab("https://example.company")));
        global::Xunit.Assert.False(browser.keepsAwake(tab("file:///example.com")));
        ((Action)(() => { var __swiftActual1 = new Preferences().awakeSites; var __swiftExpected1 = new[] { "example.com" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        browser.prefs.keepsSitesAwake = false;
        global::Xunit.Assert.False(browser.keepsAwake(page));
        ((Action)(() => { var __swiftActual2 = browser.prefs.awakeSites; var __swiftExpected2 = new[] { "example.com" }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        browser.keepAwake(false, @for: page);
        global::Xunit.Assert.True(new Preferences().awakeSites.isEmpty);
    }
}
