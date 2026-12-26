// Generated from Tests/SearchTests/GroupWindowTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GroupWindowTests
{
    [global::Xunit.Fact]
    public void testHeadingAloneStillReservesTheHeightAndAPinCanLandAtTheEnd()
    {
        var drawn = new SideBar.GroupWindow(steps: new[] { 30, 58, 30 }, top: 100, gap: 2, bands: new[] { (0, 90) });
        global::Xunit.Assert.True(drawn.slots.isEmpty);
        ((Action)(() => { var __swiftActual1 = drawn.bottom(gap: 2, ghost: false); var __swiftExpected1 = 116; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = drawn.trailing; var __swiftExpected2 = 118; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = drawn.bottom(gap: 2, ghost: true); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }
}
