// Generated from Tests/SearchTests/ExtensionPinOrderTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPinOrderTests
{
    private List<NSWindow> windows = new List<NSWindow> {  };

    [global::Xunit.Fact]
    public void testTheOrderFirstThenTheOnesItDoesntHold()
    {
        ((Action)(() => { var __swiftActual1 = Extensions.ordered(new[] { "a", "b", "c", "d" }, by: new[] { "c", "a" }); var __swiftExpected1 = new[] { "c", "a", "b", "d" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testIdsNoLongerPinnedOrRepeatedAreLeftOut()
    {
        ((Action)(() => { var __swiftActual2 = Extensions.ordered(new[] { "a", "b" }, by: new[] { "gone", "b", "b", "a" }); var __swiftExpected2 = new[] { "b", "a" }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testMovedForwardAndBack()
    {
        var all = new[] { "a", "b", "c", "d", "e" };
        ((Action)(() => { var __swiftActual3 = Extensions.moving("e", to: 0, shown: all, all: all); var __swiftExpected3 = new[] { "e", "a", "b", "c", "d" }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = Extensions.moving("a", to: 2, shown: all, all: all); var __swiftExpected4 = new[] { "b", "c", "a", "d", "e" }; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testOneNotShownKeepsItsPlace()
    {
        var all = new[] { "a", "off", "b", "c" };
        ((Action)(() => { var __swiftActual5 = Extensions.moving("c", to: 0, shown: new[] { "a", "b", "c" }, all: all); var __swiftExpected5 = new[] { "c", "off", "a", "b" }; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testAMoveToNowhereChangesNothing()
    {
        var all = new[] { "a", "b" };
        ((Action)(() => { var __swiftActual6 = Extensions.moving("a", to: 0, shown: all, all: all); var __swiftExpected6 = all; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = Extensions.moving("a", to: 5, shown: all, all: all); var __swiftExpected7 = all; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = Extensions.moving("x", to: 1, shown: all, all: all); var __swiftExpected8 = all; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
    }

    [global::Xunit.Fact]
    public void testPinningGoesLastAndUnpinningLeaves()
    {
        ((Action)(() => { var __swiftActual9 = Extensions.pinning("b", true, pinned: new[] { "a", "c" }); var __swiftExpected9 = new[] { "a", "c", "b" }; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = Extensions.pinning("a", false, pinned: new[] { "c", "a", "b" }); var __swiftExpected10 = new[] { "c", "b" }; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public async Task testADragMovesAndAClickPresses()
    {
        await dragThenClick(button: true);
    }

    [global::Xunit.Fact]
    public async Task testASquareStillDragsAndTaps()
    {
        await dragThenClick(button: false);
    }

    private sealed class Row : ObservableObject
    {
        public List<string> ids;

        public List<string> pressed = new List<string> {  };

        public Row(List<string> ids)
        {
            this.ids = ids;
        }
    }

    private record struct RowView(bool button) : View
    {
        public bool button { get; init; } = button;
        public Row model;
    }
}
