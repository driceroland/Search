// Generated from Tests/SearchTests/FoldFlingTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FoldFlingTests
{
    private bool caughtBefore(NSPoint point, bool right = false)
    {
        var inWindow = ((((point.x >= 0) && (point.x < size.width)) && (point.y >= 0)) && (point.y < size.height));
        var distance = (right ? (size.width - point.x) : point.x);
        var past = (right ? (point.x - size.width) : (-point.x));
        var beside = ((((past > 0) && (past < Fold.overshoot)) && (point.y >= 0)) && (point.y < size.height));
        return (((inWindow && (distance < Fold.edge))) || beside);
    }

    [global::Xunit.Fact]
    public void testAFlingPastTheBandWasMissedAndNowCounts()
    {
        var last = new NSPoint(x: 180, y: 400);
        var point = new NSPoint(x: (-90), y: 410);
        global::Xunit.Assert.False(caughtBefore(last));
        global::Xunit.Assert.False((caughtBefore(point)), "the old edge and band both miss this move");
        global::Xunit.Assert.True(Fold.flung(from: last, to: point, size: size, right: false));
    }

    [global::Xunit.Fact]
    public void testTheColumnOnTheRight()
    {
        var last = new NSPoint(x: 1000, y: 300);
        var point = new NSPoint(x: 1300, y: 300);
        global::Xunit.Assert.False(caughtBefore(point, right: true));
        global::Xunit.Assert.True(Fold.flung(from: last, to: point, size: size, right: true));
        global::Xunit.Assert.False(Fold.flung(from: last, to: new NSPoint(x: (-100), y: 300), size: size, right: true));
    }

    [global::Xunit.Fact]
    public void testOtherEdgesAndCornersDoNotCount()
    {
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: 40, y: 20), to: new NSPoint(x: (-60), y: (-120)), size: size, right: false));
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: 40, y: 780), to: new NSPoint(x: (-60), y: 900), size: size, right: false));
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: 1100, y: 400), to: new NSPoint(x: 1300, y: 400), size: size, right: false));
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: 300, y: 10), to: new NSPoint(x: 300, y: (-50)), size: size, right: false));
    }

    [global::Xunit.Fact]
    public void testOnlyFromInsideTheWindow()
    {
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: (-20), y: 400), to: new NSPoint(x: (-120), y: 400), size: size, right: false));
        global::Xunit.Assert.False(Fold.flung(from: null, to: new NSPoint(x: (-120), y: 400), size: size, right: false));
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: (-120), y: 400), to: new NSPoint(x: 100, y: 400), size: size, right: false));
        global::Xunit.Assert.False(Fold.flung(from: new NSPoint(x: 300, y: 400), to: new NSPoint(x: 100, y: 400), size: size, right: false));
    }
}
