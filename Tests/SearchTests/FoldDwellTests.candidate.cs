// Generated from Tests/SearchTests/FoldDwellTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FoldDwellTests
{
    [global::Xunit.Fact]
    public void testOnlyTheColumnInFrontTrustsThePointersPosition()
    {
        global::Xunit.Assert.True(Fold.frontColumn(sidebar: true, key: true, main: false));
        global::Xunit.Assert.True(Fold.frontColumn(sidebar: true, key: false, main: true));
        global::Xunit.Assert.False(Fold.frontColumn(sidebar: true, key: false, main: false));
        global::Xunit.Assert.False(Fold.frontColumn(sidebar: false, key: true, main: true));
    }

    [global::Xunit.Fact]
    public void testTheStripWaitsNoLongerThanTheColumn()
    {
        ((Action)(() => { var __swiftActual1 = Fold.dwell; var __swiftExpected1 = 0.05; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1, 0.0001); }))();
    }

    [global::Xunit.Fact]
    public void testAPointerStillRisingIsOnItsWayToTheMenuBar()
    {
        global::Xunit.Assert.True(Fold.rising(from: new NSPoint(x: 400, y: 797), to: new NSPoint(x: 402, y: 799)));
    }

    [global::Xunit.Fact]
    public void testAPointerAtRestOrAlongTheEdgeWaitsOutTheDwell()
    {
        global::Xunit.Assert.False(Fold.rising(from: new NSPoint(x: 400, y: 799), to: new NSPoint(x: 400, y: 799)));
        global::Xunit.Assert.False(Fold.rising(from: new NSPoint(x: 400, y: 798), to: new NSPoint(x: 460, y: 798)));
        global::Xunit.Assert.False(Fold.rising(from: new NSPoint(x: 400, y: 799), to: new NSPoint(x: 400, y: 797)));
        global::Xunit.Assert.False(Fold.rising(from: null, to: new NSPoint(x: 400, y: 799)));
    }

    [global::Xunit.Fact]
    public void testTheEdgeWaitsForTheButtonToBeLetGo()
    {
        global::Xunit.Assert.True(Fold.edgeBrings(pressed: 0));
        global::Xunit.Assert.False(Fold.edgeBrings(pressed: 1));
        global::Xunit.Assert.False(Fold.edgeBrings(pressed: (1 | 4)));
        global::Xunit.Assert.True(Fold.edgeBrings(pressed: 2));
        global::Xunit.Assert.True(Fold.edgeBrings(pressed: 4));
    }
}
