// Generated from Sources/Search/PopUnders.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PopUnders
{
    public static bool on(Uri? @for)
    {
        return (Shield.shared.enabled && (!Shield.shared.isPaused)(on: @for?.host()));
    }
}
