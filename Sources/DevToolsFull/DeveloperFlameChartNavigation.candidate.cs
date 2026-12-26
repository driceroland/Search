// Generated from Sources/DevToolsFull/DeveloperFlameChartNavigation.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperFlameChartNavigation
{
    modern,
    classic,
}

internal static class DeveloperFlameChartNavigationRawValues
{
    public static string RawValue(DeveloperFlameChartNavigation value) => value switch
    {
        DeveloperFlameChartNavigation.modern => "modern",
        DeveloperFlameChartNavigation.classic => "classic",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}
