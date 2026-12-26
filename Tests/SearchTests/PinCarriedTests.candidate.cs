// Generated from Tests/SearchTests/PinCarriedTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinCarriedTests
{
    [global::Xunit.Fact]
    public void testDownIntoAWiderRowLandsByCentre()
    {
        ((Action)(() => { var __swiftActual1 = PinCarried.target(travel: new CGSize(width: 0, height: 46), from: 2, cells: cells); var __swiftExpected1 = 4; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = PinCarried.target(travel: new CGSize(width: (-120), height: 46), from: 2, cells: cells); var __swiftExpected2 = 3; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
