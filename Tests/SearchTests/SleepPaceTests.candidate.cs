// Generated from Tests/SearchTests/SleepPaceTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SleepPaceTests
{
    [global::Xunit.Fact]
    public void testNormalIsTheHalfHourThereWasBefore()
    {
        ((Action)(() => { var __swiftActual1 = SleepPace.normal.wait; var __swiftExpected1 = (30 * 60); global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }
}
