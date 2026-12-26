// Generated from Sources/Search/ExtensionWorkerRestarts.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ExtensionWorkerRestarts
{
    public ExtensionWorkerRestarts() { }

    public static readonly TimeInterval spacing = 60;

    public static readonly TimeInterval longest = (8 * 60);

    public static readonly long limit = 5;

    public static readonly TimeInterval healthy = (10 * 60);

    public long attempts = 0;

    public DateTimeOffset? last;

    public DateTimeOffset? pending;

    public bool gaveUp = false;

    public static TimeInterval wait(long after)
    {
        if (!((after > 0)))
        {
            return 0;
        }
        return Math.Min(longest, (spacing * pow)(2, checked((double)((Math.Min(after, 16) - 1)))));
    }

    public void started(DateTimeOffset at)
    {
        pending = null;
        if (!((!gaveUp)))
        {
            return;
        }
        if ((last.map((__swiftArg1_0) => (at.timeIntervalSince(__swiftArg1_0) >= Self.healthy)) ?? true))
        {
            clear();
        }
    }

    public bool isPending(DateTimeOffset date)
    {
        return (pending == date);
    }

    private void clear()
    {
        attempts = 0;
        gaveUp = false;
        pending = null;
    }
}
