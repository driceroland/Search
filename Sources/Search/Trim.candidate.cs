// Generated from Sources/Search/Trim.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Trim
{
    private static readonly ulong margin = (64 << 20);

    private static void look()
    {
        queue.async(() => lookNow());
    }

    private static void lookNow()
    {
        if (!((footprint() > (after + margin))))
        {
            return;
        }
        malloc_zone_pressure_relief(null, 0);
        after = footprint();
    }
}
