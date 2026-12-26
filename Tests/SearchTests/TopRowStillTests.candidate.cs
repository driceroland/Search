// Generated from Tests/SearchTests/TopRowStillTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TopRowStillTests
{
    [global::Xunit.Fact]
    public void testTheBarGivesNothingWhereThereIsNoSpace()
    {
        ((Action)(() => { var __swiftActual1 = SpaceSwipe.blockedGive(120, sidebar: false); var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = SpaceSwipe.blockedGive((-120), sidebar: false); var __swiftExpected2 = 0; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testTheColumnStillGivesAQuarter()
    {
        ((Action)(() => { var __swiftActual3 = SpaceSwipe.blockedGive(120, sidebar: true); var __swiftExpected3 = 30; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = SpaceSwipe.blockedGive((-40), sidebar: true); var __swiftExpected4 = (-10); global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
