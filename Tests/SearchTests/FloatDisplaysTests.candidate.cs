// Generated from Tests/SearchTests/FloatDisplaysTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FloatDisplaysTests
{
    [global::Xunit.Fact]
    public void testPushingAtTheSideWithADisplayPastItGoesOver()
    {
        var moved = new NSRect(x: 1300, y: 300, width: 440, height: 247);
        var spot = new NSPoint(x: ((1512 - 6) - 440), y: 300);
        global::Xunit.Assert.True(Float.crossing(moved, kept: spot, from: left, toward: new[] { left, right }));
        var back = new NSRect(x: 1400, y: 300, width: 440, height: 247);
        global::Xunit.Assert.True(Float.crossing(back, kept: new NSPoint(x: 1518, y: 300), from: right, toward: new[] { left, right }));
    }

    [global::Xunit.Fact]
    public void testPushingAtASideWithNothingPastItIsHeld()
    {
        var off = new NSRect(x: (-60), y: 300, width: 440, height: 247);
        global::Xunit.Assert.False(Float.crossing(off, kept: new NSPoint(x: 6, y: 300), from: left, toward: new[] { left, right }));
        var up = new NSRect(x: 300, y: 900, width: 440, height: 247);
        global::Xunit.Assert.False(Float.crossing(up, kept: new NSPoint(x: 300, y: 700), from: left, toward: new[] { left, right }));
        var side = new NSRect(x: 1300, y: 300, width: 440, height: 247);
        global::Xunit.Assert.False(Float.crossing(side, kept: new NSPoint(x: 1066, y: 300), from: left, toward: new[] { left }));
        global::Xunit.Assert.False(Float.crossing(side, kept: side.origin, from: left, toward: new[] { left, right }));
    }

    [global::Xunit.Fact]
    public void testOnlyTheStretchOfEdgeTheWindowIsAlongCounts()
    {
        var high = new NSRect(x: 1300, y: 900, width: 440, height: 60);
        global::Xunit.Assert.False(Float.crossing(high, kept: new NSPoint(x: 1066, y: 900), from: left, toward: new[] { left, right }));
    }
}
