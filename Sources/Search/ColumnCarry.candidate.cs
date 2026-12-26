// Generated from Sources/Search/ColumnCarry.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ColumnCarry
{
    private static CALayer? overlay;

    public static bool sliding
    {
        get
        {
            return (overlay != null);
        }
    }

    public static Guid? pending;
}
