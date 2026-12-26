// Generated from Tests/SearchTests/HistoryExportTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HistoryExportTests
{
    private History fresh()
    {
        return new History(@file: $"history-export-{(Guid.NewGuid().uuidString)}.json");
    }
}
