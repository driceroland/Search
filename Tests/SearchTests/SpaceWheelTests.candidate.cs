// Generated from Tests/SearchTests/SpaceWheelTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpaceWheelTests
{
    [global::Xunit.Fact]
    public void testEachNotchIsOneStepTurnedSteadily()
    {
        ((Action)(() => { var __swiftActual2 = run(turn((-1), count: 5, every: 0.1), notched: true); var __swiftExpected2 = new[] { 1, 1, 1, 1, 1 }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = run(turn(1, count: 3, every: 0.15), notched: true); var __swiftExpected3 = new[] { (-1), (-1), (-1) }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testAcceleratedNotchesStillOneStepEach()
    {
        List<(double, TimeInterval)> fast = new List<(double, TimeInterval)> { ((-1), 0), ((-3), 0.06), ((-7.5), 0.12), ((-12), 0.18) };
        ((Action)(() => { var __swiftActual4 = run(fast, notched: true); var __swiftExpected4 = new[] { 1, 1, 1, 1 }; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = run(new[] { ((-0.1), 0), ((-0.1), 0.2) }, notched: true); var __swiftExpected5 = new[] { 1, 1 }; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testTurningBackStepsBackAtOnce()
    {
        List<(double, TimeInterval)> there = new List<(double, TimeInterval)> { ((-1), 0), ((-1), 0.1), (1, 0.2), (1, 0.3) };
        ((Action)(() => { var __swiftActual6 = run(there, notched: true); var __swiftExpected6 = new[] { 1, 1, (-1), (-1) }; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testOneNotchAfterARestIsOneStep()
    {
        ((Action)(() => { var __swiftActual8 = run(new[] { ((-1), 0), ((-1), 5), ((-1), 10) }, notched: true); var __swiftExpected8 = new[] { 1, 1, 1 }; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
    }

    [global::Xunit.Fact]
    public void testSmoothedNotchIsOneStep()
    {
        ((Action)(() => { var __swiftActual9 = run(turn((-6), count: 6, every: 0.008), notched: false); var __swiftExpected9 = new[] { 1 }; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = run(turn((-6), count: 18, every: 0.008), notched: false); var __swiftExpected10 = new[] { 1, 1, 1 }; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = run(turn(6, count: 18, every: 0.008), notched: false); var __swiftExpected11 = new[] { (-1), (-1), (-1) }; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
    }

    [global::Xunit.Fact]
    public void testSmoothedBigStepIsStillOneStep()
    {
        ((Action)(() => { var __swiftActual12 = run(new[] { ((-200), 0) }, notched: false); var __swiftExpected12 = new[] { 1 }; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testSmoothedWobbleTheOtherWayStartsAfresh()
    {
        List<(double, TimeInterval)> wobble = new List<(double, TimeInterval)> { ((-20), 0), (2, 0.01), ((-20), 0.02), ((-20), 0.03) };
        ((Action)(() => { var __swiftActual13 = run(wobble, notched: false); var __swiftExpected13 = new[] { 1 }; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
    }

    [global::Xunit.Fact]
    public void testMouseWheelsKeepTheirWay()
    {
        var notch = panEvent(dx: (-1), points: false, inverted: false);
        ((Action)(() => { var __swiftActual14 = WheelSteps.along(dx: notch.scrollingDeltaX, dy: 0, sidebar: true, pen: false); var __swiftExpected14 = 1; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        ((Action)(() => { var __swiftActual15 = run(new[] { (1, 100) }, notched: true); var __swiftExpected15 = new[] { (-1) }; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        ((Action)(() => { var __swiftActual16 = WheelSteps.along(dx: 0, dy: (-1), sidebar: false, pen: false); var __swiftExpected16 = (-1); global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        ((Action)(() => { var __swiftActual17 = WheelSteps.along(dx: 0, dy: (-1), sidebar: false, pen: true); var __swiftExpected17 = (-1); global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        ((Action)(() => { var __swiftActual18 = WheelSteps.along(dx: 2, dy: 5, sidebar: true, pen: true); var __swiftExpected18 = 0; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
        ((Action)(() => { var __swiftActual19 = WheelSteps.along(dx: 2, dy: 5, sidebar: true, pen: false); var __swiftExpected19 = 0; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
    }
}
