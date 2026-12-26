// Generated from Tests/SearchTests/PinLooksAwakeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinLooksAwakeTests
{
    [global::Xunit.Fact]
    public void testAPinWaitingSinceLaunchLooksAwake()
    {
        var tab = restored(pinned: true);
        global::Xunit.Assert.True((tab.asleep), "it holds no page yet");
        global::Xunit.Assert.False((tab.looksAsleep), "but nothing let it go");
    }

    [global::Xunit.Fact]
    public void testATabWaitingSinceLaunchStillLooksAsleep()
    {
        var tab = restored(pinned: false);
        global::Xunit.Assert.True(tab.looksAsleep);
    }

    [global::Xunit.Fact]
    public void testAPinPutDownLooksAsleep()
    {
        var tab = restored(pinned: true);
        tab.rest();
        global::Xunit.Assert.True(tab.asleep);
        global::Xunit.Assert.True((tab.looksAsleep), "⌘W on a pin puts it down");
    }

    [global::Xunit.Fact]
    public void testDimWaitingPinsSwitch()
    {
        global::Xunit.Assert.False(Tab.looksAsleep(asleep: true, pinned: true, restored: true, dimsWaitingPins: false));
        global::Xunit.Assert.True(Tab.looksAsleep(asleep: true, pinned: true, restored: true, dimsWaitingPins: true));
        global::Xunit.Assert.False((Tab.looksAsleep(asleep: false, pinned: true, restored: false, dimsWaitingPins: true)), "an open pin stays awake");
        global::Xunit.Assert.True(Tab.looksAsleep(asleep: true, pinned: false, restored: true, dimsWaitingPins: false));
    }

    [global::Xunit.Fact]
    public void testDimWaitingPinsIsOffByDefault()
    {
        var prefs = Shared.prefs;
        var before = prefs.dimsWaitingPins;
        try
        {
            prefs.dimsWaitingPins = true;
            global::Xunit.Assert.True(restored(pinned: true).looksAsleep);
            prefs.dimsWaitingPins = false;
            global::Xunit.Assert.False(restored(pinned: true).looksAsleep);
        }
        finally
        {
            prefs.dimsWaitingPins = before;
        }
    }
}
