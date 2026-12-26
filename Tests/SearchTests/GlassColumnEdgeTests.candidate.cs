// Generated from Tests/SearchTests/GlassColumnEdgeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GlassColumnEdgeTests
{
    [global::Xunit.Fact]
    public void testNoHairlineOnTheGlassBesideThePage()
    {
        global::Xunit.Assert.False(SideBar.edgeLine(onFrame: false, onGlass: true, homeBehind: false, folded: false));
    }

    [global::Xunit.Fact]
    public void testHairlineEdgeToEdgeWithoutGlass()
    {
        global::Xunit.Assert.True(SideBar.edgeLine(onFrame: false, onGlass: false, homeBehind: false, folded: false));
    }

    [global::Xunit.Fact]
    public void testHairlineFoldedOutOverThePage()
    {
        global::Xunit.Assert.True(SideBar.edgeLine(onFrame: false, onGlass: false, homeBehind: false, folded: true));
    }

    [global::Xunit.Fact]
    public void testNoHairlineBesideTheCard()
    {
        global::Xunit.Assert.False(SideBar.edgeLine(onFrame: true, onGlass: false, homeBehind: false, folded: false));
        global::Xunit.Assert.False(SideBar.edgeLine(onFrame: true, onGlass: true, homeBehind: false, folded: false));
    }

    [global::Xunit.Fact]
    public void testHomeBehindTheTabsKeepsItsLine()
    {
        global::Xunit.Assert.True(SideBar.edgeLine(onFrame: true, onGlass: false, homeBehind: true, folded: false));
        global::Xunit.Assert.False(SideBar.edgeLine(onFrame: true, onGlass: false, homeBehind: true, folded: true));
    }
}
