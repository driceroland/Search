// Generated from Tests/SearchTests/RoomySquaresTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class RoomySquaresTests
{
    [global::Xunit.Fact]
    public void testSquareForRoomyAndSquares()
    {
        ((Action)(() => { var __swiftActual1 = SideBar.square(roomy: false, squares: false); var __swiftExpected1 = 34; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = SideBar.square(roomy: false, squares: true); var __swiftExpected2 = 34; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = SideBar.square(roomy: true, squares: false); var __swiftExpected3 = 34; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = SideBar.square(roomy: true, squares: true); var __swiftExpected4 = 44; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testALineInsideRoomierTabsOnlyWhileItIsOn()
    {
        var line = (SettingsIndex.item("sidebar.roomy.squares") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual6 = line.within; var __swiftExpected6 = "sidebar.roomy"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.False((SettingsIndex.drawn.contains((__swiftArg7_0) => (__swiftArg7_0.id == line.id))), "a line, not a row");
        global::Xunit.Assert.True(SettingsIndex.find("pinned squares").contains((__swiftArg8_0) => (__swiftArg8_0.id == line.id)));
        var prefs = new Preferences();
        var was = (prefs.sidebar, prefs.sideIcons, prefs.roomyTabs);
        try
        {
            prefs.sidebar = true;
            prefs.sideIcons = false;
            prefs.roomyTabs = false;
            global::Xunit.Assert.False(SettingsIndex.applies(line, prefs));
            var row = (SettingsIndex.item("sidebar.roomy") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            global::Xunit.Assert.True((SettingsIndex.applies(row, prefs)), "the row counts by its own switch");
            prefs.roomyTabs = true;
            global::Xunit.Assert.True(SettingsIndex.applies(line, prefs));
        }
        finally
        {
            (prefs.sidebar, prefs.sideIcons, prefs.roomyTabs) = was;
        }
    }
}
