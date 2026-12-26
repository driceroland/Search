// Generated from Sources/DevToolsFull/DeveloperPerformanceHistoryMenu.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceHistoryMenu(List<DeveloperPerformanceRecordings.Entry> entries, string current, Action<DeveloperPerformanceRecordings.Entry> choose) : View
{
    public List<DeveloperPerformanceRecordings.Entry> entries { get; init; } = entries;
    public string current { get; init; } = current;
    public Action<DeveloperPerformanceRecordings.Entry> choose { get; init; } = choose;
}
