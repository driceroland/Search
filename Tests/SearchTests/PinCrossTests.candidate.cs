// Generated from Tests/SearchTests/PinCrossTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinCrossTests
{
    private Browser browser;

    private Tab pin(bool everywhere = false)
    {
        var tab = new Tab(configuration: Web.configuration(space: browser.spaceID));
        tab.setAddressOptimistically(home);
        tab.pin = "P";
        tab.pinID = Guid.NewGuid();
        tab.home = home;
        tab.everywhere = everywhere;
        browser.prepare(tab);
        browser.insert(tab, at: browser.tabs.count);
        return tab;
    }

    [global::Xunit.Fact]
    public void testAPinThatCrossesIsTheSamePin()
    {
        var tab = pin();
        var id = tab.pinID;
        var fresh = cross(tab);
        ((Action)(() => { var __swiftActual2 = fresh.pin; var __swiftExpected2 = "P"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = fresh.pinID; var __swiftExpected3 = id; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = fresh.home; var __swiftExpected4 = home; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testAPinEverySpaceShowsStaysInEverySpace()
    {
        var fresh = cross(pin(everywhere: true));
        global::Xunit.Assert.True((fresh.everywhere), "A shared pin would be written back as this space's own");
    }

    [global::Xunit.Fact]
    public void testAPinOnlyHereStaysOnlyHere()
    {
        global::Xunit.Assert.False(cross(pin()).everywhere);
    }
}
