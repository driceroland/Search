// Generated from Sources/Search/FrameRate.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum FastPages
{
    never,
    onPower,
    always,
}

internal static class FastPagesRawValues
{
    public static string RawValue(FastPages value) => value switch
    {
        FastPages.never => "never",
        FastPages.onPower => "onPower",
        FastPages.always => "always",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class FrameRate
{
    public static bool fast = false;

    private static bool watching = false;

    public static void apply(WKPreferences to)
    {
        if (!(fast && (near60 != null)))
        {
            return;
        }
        set(false, @in: to);
        changed.add(to);
    }
}
