// Generated from Tests/SearchTests/SleepPausedPlayerTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SleepPausedPlayerTests
{
    private Browser browser;

    private Tab tab(DateTimeOffset? heard)
    {
        var tab = new Tab(configuration: new WKWebViewConfiguration());
        tab.touch(at: DateTimeOffset.UtcNow.addingTimeInterval((-(40 * 60))));
        tab.lastHeard = heard;
        return tab;
    }

    [global::Xunit.Fact]
    public void testQuietPageSleepsAfterTheWait()
    {
        global::Xunit.Assert.True(browser.leftLongEnough(tab(heard: null), SleepPace.normal.wait));
    }

    [global::Xunit.Fact]
    public void testPausedPlayerWaitsLonger()
    {
        var paused = tab(heard: DateTimeOffset.UtcNow.addingTimeInterval((-(35 * 60))));
        global::Xunit.Assert.False(browser.leftLongEnough(paused, SleepPace.normal.wait));
        global::Xunit.Assert.False(browser.leftLongEnough(paused, SleepPace.sooner.wait));
    }

    [global::Xunit.Fact]
    public void testPausedPlayerSleepsAfterLater()
    {
        var paused = tab(heard: DateTimeOffset.UtcNow.addingTimeInterval((-(SleepPace.later.wait - 60))));
        global::Xunit.Assert.True(browser.leftLongEnough(paused, SleepPace.normal.wait));
    }

    [global::Xunit.Fact]
    public void testMemoryPressureDoesNotWait()
    {
        var paused = tab(heard: DateTimeOffset.UtcNow.addingTimeInterval((-60)));
        global::Xunit.Assert.True(browser.leftLongEnough(paused, (5 * 60), pressed: true));
    }

    [global::Xunit.Fact]
    public void testStillNeedsTheLook()
    {
        var paused = tab(heard: DateTimeOffset.UtcNow.addingTimeInterval((-((3 * 60) * 60))));
        paused.touch(at: DateTimeOffset.UtcNow);
        global::Xunit.Assert.False(browser.leftLongEnough(paused, SleepPace.normal.wait));
    }
}
