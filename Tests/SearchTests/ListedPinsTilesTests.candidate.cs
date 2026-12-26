// Generated from Tests/SearchTests/ListedPinsTilesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ListedPinsTilesTests
{
    [global::Xunit.Fact]
    public void testOffByDefault()
    {
        var key = Preferences.listedPinsTilesKey;
        var saved = Store.settings.@object(forKey: key);
        try
        {
            Store.settings.removeObject(forKey: key);
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.listedPinsTiles);
            global::Xunit.Assert.True((Store.settings.@object(forKey: key)) is null, "nothing written for the default");
            prefs.listedPinsTiles = true;
            global::Xunit.Assert.True((new Preferences().listedPinsTiles), "turned on, it stays on");
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
        }
    }

    [global::Xunit.Fact]
    public void testShowsOnlyWithPinnedRows()
    {
        var prefs = new Preferences();
        var before = (prefs.sidebar, prefs.listsPins, prefs.listedPinsTiles);
        try
        {
            prefs.sidebar = true;
            prefs.listsPins = true;
            prefs.listedPinsTiles = true;
            global::Xunit.Assert.True(prefs.showsListedPinTiles);
            prefs.listsPins = false;
            global::Xunit.Assert.False((prefs.showsListedPinTiles), "Pinned rows off: no tiles");
        }
        finally
        {
            (prefs.sidebar, prefs.listsPins, prefs.listedPinsTiles) = before;
        }
    }

    [global::Xunit.Fact]
    public void testItsRowInSettings()
    {
        var item = (SettingsIndex.item("pins.listedTiles") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = item.keys; var __swiftExpected1 = new[] { Preferences.listedPinsTilesKey }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = item.parent; var __swiftExpected2 = "pins.list"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        foreach (var words in new[] { "zen essentials", "bare tile", "listed pins" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg3_0) => (__swiftArg3_0.id == "pins.listedTiles"))), words);
        }
        var prefs = new Preferences();
        var before = (prefs.sidebar, prefs.listsPins);
        try
        {
            (prefs.sidebar, prefs.listsPins) = (true, true);
            global::Xunit.Assert.True(SettingsIndex.applies(item, prefs));
            prefs.listsPins = false;
            global::Xunit.Assert.False(SettingsIndex.applies(item, prefs));
            ((Action)(() => { var __swiftActual4 = SettingsIndex.needs(item, prefs); var __swiftExpected4 = "Only with Pinned rows on"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        }
        finally
        {
            (prefs.sidebar, prefs.listsPins) = before;
        }
    }

    [global::Xunit.Fact]
    public void testGridSlotPicksNearestListedCell()
    {
        var cells = SideBar.pinCells(4, room: 200, square: SideBar.listedSquare(34), uniform: true);
        var first = cells[0];
        ((Action)(() => { var __swiftActual6 = PinDrop.gridSlot(new CGPoint(x: first.midX, y: first.midY), cells: cells); var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        var last = cells[3];
        ((Action)(() => { var __swiftActual7 = PinDrop.gridSlot(new CGPoint(x: last.midX, y: last.midY), cells: cells); var __swiftExpected7 = 3; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }
}
