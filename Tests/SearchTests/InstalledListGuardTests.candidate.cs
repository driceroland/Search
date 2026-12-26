// Generated from Tests/SearchTests/InstalledListGuardTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class InstalledListGuardTests
{
    [global::Xunit.Fact]
    public void testReadableListReadsAsIs()
    {
        var dir = folder();
        var @file = dir.appendingPathComponent("installed.json");
        new JSONEncoder().encode(new[] { one }).write(to: @file);
        var read = InstalledList.read(@file);
        ((Action)(() => { var __swiftActual1 = read.items; var __swiftExpected1 = new[] { one }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.True(read.writable);
    }
}
