// Generated from Sources/DevToolsFull/DeveloperMemoryFilters.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperHeapStringScan(Dictionary<long, string> values, long @checked, long total)
{
    public Dictionary<long, string> values { get; init; } = values;
    public long @checked { get; init; } = @checked;
    public long total { get; init; } = total;
    public bool truncated
    {
        get
        {
            return (@checked < total);
        }
    }
}
