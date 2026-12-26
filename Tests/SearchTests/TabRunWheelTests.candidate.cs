// Generated from Tests/SearchTests/TabRunWheelTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabRunWheelTests
{
    [global::Xunit.Fact]
    public void testAWheelOverAFullRunMovesItSideways()
    {
        global::Xunit.Assert.True(sideways(dy: (-1)));
        global::Xunit.Assert.True(sideways(dy: 3));
        global::Xunit.Assert.True(sideways(dy: (-4), precise: true));
    }

    [global::Xunit.Fact]
    public void testHowFarTheRunMoves()
    {
        ((Action)(() => { var __swiftActual1 = WheelSteps.runShift(dy: (-1), precise: false); var __swiftExpected1 = WheelSteps.notch; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = WheelSteps.runShift(dy: 2, precise: false); var __swiftExpected2 = (-(2 * WheelSteps.notch)); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = WheelSteps.runShift(dy: (-7), precise: true); var __swiftExpected3 = 7; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = WheelSteps.runOrigin(at: 10, by: (-50), content: 1000, shown: 200); var __swiftExpected4 = 0; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = WheelSteps.runOrigin(at: 790, by: 50, content: 1000, shown: 200); var __swiftExpected5 = 800; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = WheelSteps.runOrigin(at: 100, by: 24, content: 1000, shown: 200); var __swiftExpected6 = 124; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }
}
