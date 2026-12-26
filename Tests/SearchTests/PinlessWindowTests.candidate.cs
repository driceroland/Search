// Generated from Tests/SearchTests/PinlessWindowTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinlessWindowTests
{
    [global::Xunit.Fact]
    public void testTheWindowRecordKeepsTheChoice()
    {
        var @record = new WindowRecord();
        @record.pinless = true;
        var data = new JSONEncoder().encode(@record);
        ((Action)(() => { var __swiftActual6 = new JSONDecoder().decode(WindowRecord.self, from: data).pinless; var __swiftExpected6 = true; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        var old = new JSONEncoder().encode(new WindowRecord());
        global::Xunit.Assert.True((new JSONDecoder().decode(WindowRecord.self, from: old).pinless) is null, "a line written before it: shown");
    }
}
