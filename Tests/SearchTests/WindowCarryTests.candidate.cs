// Generated from Tests/SearchTests/WindowCarryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WindowCarryTests
{
    private WindowRecord window(string frame)
    {
        var @record = new WindowRecord();
        @record.frame = frame;
        return @record;
    }
}
