// Generated from Tests/SearchTests/PinSplitTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinSplitTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<Tab> made = new List<Tab> {  };

    private Action? restorePreferences;

    [global::Xunit.Fact]
    public void testAPairsCrossDeletesBothPinsAsAnyPinnedRow()
    {
        var browser = makeBrowser();
        var tabs = made;
        browser.pair(tabs[1], with: tabs[0], onLeft: false);
        browser.pin(tabs[0]);
        global::Xunit.Assert.NotNull(browser.pinnedPair(of: tabs[0]));
        ((Action)(() => { var __swiftActual1 = RowCross.symbol(pinned: (tabs[1].pin != null), deletes: false); var __swiftExpected1 = "minus"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = RowCross.symbol(pinned: (tabs[1].pin != null), deletes: true); var __swiftExpected2 = "xmark"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        browser.select(tabs[2]);
        browser.deletePin(tabs[1]);
        global::Xunit.Assert.False((browser.tabs.contains((__swiftArg3_0) => ((__swiftArg3_0.id == tabs[0].id) || (__swiftArg3_0.id == tabs[1].id)))), "both pages go");
        global::Xunit.Assert.False((browser.tabs.contains((__swiftArg4_0) => (__swiftArg4_0.pin != null))), "no pin left behind");
        global::Xunit.Assert.True(Pins.defs(browser.spaceID).isEmpty);
    }

    [global::Xunit.Fact]
    public void testPuttingAwayTheOtherPaneOfAnActivePinnedSplitLeavesIt()
    {
        var browser = makeBrowser();
        var tabs = made;
        browser.pair(tabs[1], with: tabs[0], onLeft: false);
        browser.pin(tabs[0]);
        browser.select(tabs[2]);
        browser.select(tabs[1]);
        ((Action)(() => { var __swiftActual5 = browser.activeID; var __swiftExpected5 = tabs[1].id; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        browser.closeTab(tabs[0]);
        ((Action)(() => { var __swiftActual6 = browser.activeID; var __swiftExpected6 = tabs[2].id; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.True((tabs[0].asleep && tabs[1].asleep));
        global::Xunit.Assert.NotNull(browser.pinnedPair(of: tabs[0]));
    }

    [global::Xunit.Fact]
    public void testATabOutsideASplitIsNotOffered()
    {
        var browser = makeBrowser();
        global::Xunit.Assert.Null(browser.pinnableSplit(made[0]));
    }
}
