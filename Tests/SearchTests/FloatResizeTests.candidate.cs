// Generated from Tests/SearchTests/FloatResizeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FloatResizeTests
{
    [global::Xunit.Fact]
    public void testDraggingStopsFlushAgainstTheScreensEdges()
    {
        var area = new NSRect(x: 0, y: 0, width: 1440, height: 875);
        var size = new NSSize(width: 440, height: 247);
        NSPoint at(double x, double y)
        {
            return Float.kept(new NSRect(origin: new NSPoint(x: x, y: y), size: size), @in: area);
        }
        ((Action)(() => { var __swiftActual1 = at(300, 200); var __swiftExpected1 = new NSPoint(x: 300, y: 200); global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = at(1200, 200); var __swiftExpected2 = new NSPoint(x: 1000, y: 200); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = at((-150), 300); var __swiftExpected3 = new NSPoint(x: 0, y: 300); global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = at(300, 800); var __swiftExpected4 = new NSPoint(x: 300, y: 628); global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = at(300, (-90)); var __swiftExpected5 = new NSPoint(x: 300, y: 0); global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = at(2000, (-400)); var __swiftExpected6 = new NSPoint(x: 1000, y: 0); global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        var huge = Float.kept(new NSRect(x: 50, y: 50, width: 1600, height: 1000), @in: area);
        ((Action)(() => { var __swiftActual7 = huge; var __swiftExpected7 = new NSPoint(x: 0, y: (-125)); global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    [global::Xunit.Fact]
    public void testEachDisplayHasItsOwnEdgesAndTheDockIsNoWall()
    {
        var main = Float.room(frame: new NSRect(x: 0, y: 0, width: 1920, height: 1080), visible: new NSRect(x: 0, y: 77, width: 1920, height: 973));
        var laptop = Float.room(frame: new NSRect(x: 1920, y: 0, width: 1512, height: 982), visible: new NSRect(x: 1920, y: 0, width: 1512, height: 950));
        ((Action)(() => { var __swiftActual8 = main; var __swiftExpected8 = new NSRect(x: 6, y: 6, width: 1908, height: 1038); global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = laptop; var __swiftExpected9 = new NSRect(x: 1926, y: 6, width: 1500, height: 938); global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        var size = new NSSize(width: 360, height: 202);
        ((Action)(() => { var __swiftActual10 = Float.kept(new NSRect(origin: new NSPoint(x: 800, y: (-40)), size: size), @in: main); var __swiftExpected10 = new NSPoint(x: 800, y: 6); global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = Float.kept(new NSRect(origin: new NSPoint(x: 800, y: 1000), size: size), @in: main); var __swiftExpected11 = new NSPoint(x: 800, y: 842); global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        var moved = new NSRect(origin: new NSPoint(x: 1700, y: (-30)), size: size);
        ((Action)(() => { var __swiftActual12 = Float.kept(moved, @in: main); var __swiftExpected12 = new NSPoint(x: 1554, y: 6); global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = Float.kept(moved, @in: laptop); var __swiftExpected13 = new NSPoint(x: 1926, y: 6); global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
    }
}
