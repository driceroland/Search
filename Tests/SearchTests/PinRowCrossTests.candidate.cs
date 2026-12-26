// Generated from Tests/SearchTests/PinRowCrossTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinRowCrossTests
{
    [global::Xunit.Fact]
    public void testOffByDefault()
    {
        var saved = Store.settings.@object(forKey: "pins.crossDeletes");
        try
        {
            Store.settings.removeObject(forKey: "pins.crossDeletes");
            global::Xunit.Assert.False(new Preferences().pinCrossDeletes);
            new Preferences().pinCrossDeletes = true;
            global::Xunit.Assert.True(new Preferences().pinCrossDeletes);
        }
        finally
        {
            Store.settings.set(saved, forKey: "pins.crossDeletes");
        }
    }

    [global::Xunit.Fact]
    public void testTheMarkUnderThePointer()
    {
        ((Action)(() => { var __swiftActual1 = RowCross.symbol(pinned: false, deletes: false); var __swiftExpected1 = "xmark"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = RowCross.symbol(pinned: false, deletes: true); var __swiftExpected2 = "xmark"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = RowCross.symbol(pinned: true, deletes: false); var __swiftExpected3 = "minus"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = RowCross.symbol(pinned: true, deletes: true); var __swiftExpected4 = "xmark"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        global::Xunit.Assert.True((RowCross.shows(pinned: false, asleep: true, deletes: false)), "A loose tab always has its cross");
        global::Xunit.Assert.True(RowCross.shows(pinned: true, asleep: false, deletes: false));
        global::Xunit.Assert.False((RowCross.shows(pinned: true, asleep: true, deletes: false)), "Nothing left to put down (#1050)");
        global::Xunit.Assert.True((RowCross.shows(pinned: true, asleep: true, deletes: true)), "Still something to delete");
    }
}
