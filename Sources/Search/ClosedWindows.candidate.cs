// Generated from Sources/Search/ClosedWindows.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ClosedWindows
{
    public record struct Entry(Guid id, Guid profileID, DateTimeOffset closedAt, long tabCount, WindowRecord @record);

    private static Uri @file
    {
        get
        {
            return Store.@file("closed-windows.json");
        }
    }

    private static readonly long cap = 25;

    public static void remember(WindowRecord @record, Guid profileID)
    {
        var tabCount = @record.rows.values.reduce(0)((__swiftArg1_0, __swiftArg1_1) => (__swiftArg1_0 + __swiftArg1_1.tabs.count));
        if (!((tabCount > 0)))
        {
            return;
        }
        var entries = all();
        entries.append(new Entry(id: @record.id, profileID: profileID, closedAt: DateTimeOffset.UtcNow, tabCount: tabCount, @record: @record));
        if ((entries.count > cap))
        {
            entries.removeFirst((entries.count - cap));
        }
        write(entries);
    }

    public static List<Entry> all(Guid profileID)
    {
        return all().filter((__swiftArg2_0) => (__swiftArg2_0.profileID == profileID)).sorted((__swiftArg3_0, __swiftArg3_1) => (__swiftArg3_0.closedAt > __swiftArg3_1.closedAt));
    }

    public static void forget(Guid profileID)
    {
        write(all().filter((__swiftArg6_0) => (__swiftArg6_0.profileID != profileID)));
    }

    private static (Uri @file, List<Entry> entries)? cache;

    private static List<Entry> all()
    {
        if ((cache is { } __swiftOptional7) && (__swiftOptional7.@file == @file))
        {
            return __swiftOptional7.entries;
        }
        var entries = read();
        cache = (@file, entries);
        return entries;
    }
}
