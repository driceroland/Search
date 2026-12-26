// Generated from Sources/DevToolsFull/DeveloperPerformanceFind.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperPerformanceFind
{
    public static readonly long limit = 10_000;

    public static long? step(long? current, long count, bool backwards)
    {
        if (!((count > 0)))
        {
            return null;
        }
        if (!((current is { } __swiftOptional3) && (__swiftOptional3 >= 0) && (__swiftOptional3 < count)))
        {
            return (backwards ? (count - 1) : 0);
        }
        return (backwards ? ((((__swiftOptional3 - 1) + count)) % count) : (((__swiftOptional3 + 1)) % count));
    }

    public static string status(long? current, long count)
    {
        if (!((count > 0)))
        {
            return "No matches";
        }
        return $"{(((((current ?? (-1))) + 1)).formatted())} of {(count.formatted())}";
    }
}

internal record struct DeveloperPerformanceFindBar(long? current, long count, long focusRequest, Action<bool> step, Action close) : View
{
    public long? current { get; init; } = current;
    public long count { get; init; } = count;
    public long focusRequest { get; init; } = focusRequest;
    public Action<bool> step { get; init; } = step;
    public Action close { get; init; } = close;
    public string query;

    private bool focused;
}
