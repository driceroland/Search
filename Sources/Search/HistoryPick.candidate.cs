// Generated from Sources/Search/HistoryPick.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class HistoryPickKeys
{
    public record struct Handlers(Func<bool> active, Func<bool> searchFocused);

    private static long depth = 0;

    private static Any? monitor;

    public static void ended()
    {
        depth = Math.Max(0, (depth - 1));
        if (!((depth == 0) && (monitor is { } __swiftOptional5)))
        {
            return;
        }
        NSEvent.removeMonitor(__swiftOptional5);
        this.monitor = null;
        handlers = new Handlers();
    }
}
