// Generated from Tests/SearchTests/CrashCountTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CrashCountTests
{
    [global::Xunit.Fact]
    public void testTwoReloadsAMinuteThenGivesUp()
    {
        var count = new CrashCount();
        var start = new Date(timeIntervalSinceReferenceDate: 1_000);
        global::Xunit.Assert.True(count.another(at: start));
        global::Xunit.Assert.True(count.another(at: start.addingTimeInterval(5)));
        global::Xunit.Assert.False(count.gaveUp);
        global::Xunit.Assert.False((count.another(at: start.addingTimeInterval(10))), "a third death within the minute is not met with a reload");
        global::Xunit.Assert.True(count.gaveUp);
    }

    [global::Xunit.Fact]
    public void testOldDeathsStopCounting()
    {
        var count = new CrashCount();
        var start = new Date(timeIntervalSinceReferenceDate: 1_000);
        global::Xunit.Assert.True(count.another(at: start));
        global::Xunit.Assert.True(count.another(at: start.addingTimeInterval(30)));
        global::Xunit.Assert.True((count.another(at: start.addingTimeInterval(61))), "the first is more than a minute old");
        global::Xunit.Assert.False(count.another(at: start.addingTimeInterval(62)));
    }
}
