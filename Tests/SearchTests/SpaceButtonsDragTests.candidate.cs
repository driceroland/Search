// Generated from Tests/SearchTests/SpaceButtonsDragTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpaceButtonsDragTests
{
    private readonly List<double> even = new List<double> { 26, 26, 26, 26 };

    [global::Xunit.Fact]
    public void testStaysPutUntilPastTheNextCentre()
    {
        ((Action)(() => { var __swiftActual1 = SpaceButtons.target(from: 0, travel: 0, sizes: even); var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = SpaceButtons.target(from: 0, travel: 27, sizes: even); var __swiftExpected2 = 0; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = SpaceButtons.target(from: 0, travel: 29, sizes: even); var __swiftExpected3 = 1; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testGoesBothWaysAndStopsAtTheEnds()
    {
        ((Action)(() => { var __swiftActual4 = SpaceButtons.target(from: 0, travel: 500, sizes: even); var __swiftExpected4 = 3; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = SpaceButtons.target(from: 3, travel: (-29), sizes: even); var __swiftExpected5 = 2; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = SpaceButtons.target(from: 3, travel: (-500), sizes: even); var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testDotsAreNarrowerSteps()
    {
        List<double> sizes = new List<double> { 26, 14, 14, 14 };
        ((Action)(() => { var __swiftActual7 = SpaceButtons.target(from: 0, travel: 21, sizes: sizes); var __swiftExpected7 = 0; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = SpaceButtons.target(from: 0, travel: 23, sizes: sizes); var __swiftExpected8 = 1; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = SpaceButtons.target(from: 2, travel: (-17), sizes: sizes); var __swiftExpected9 = 1; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }

    [global::Xunit.Fact]
    public void testRoomForThePlusAfterTheSpaces()
    {
        ((Action)(() => { var __swiftActual10 = SpaceButtons.slots(shown: true, spaces: 1); var __swiftExpected10 = 2; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = SpaceButtons.slots(shown: true, spaces: 4); var __swiftExpected11 = 5; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = SpaceButtons.slots(shown: false, spaces: 4); var __swiftExpected12 = 0; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = SpaceButtons.slots(shown: true, spaces: 0); var __swiftExpected13 = 0; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        ((Action)(() => { var __swiftActual14 = SpaceButtons.slots(shown: true, spaces: 4, plus: false); var __swiftExpected14 = 4; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        ((Action)(() => { var __swiftActual15 = SpaceButtons.slots(shown: true, spaces: 1, plus: false); var __swiftExpected15 = 1; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
    }
}
