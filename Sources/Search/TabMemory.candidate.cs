// Generated from Sources/Search/TabMemory.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

private record struct TabMemoryTitle(bool enabled, bool hovering) : ViewModifier
{
    public bool enabled { get; init; } = enabled;
    public bool hovering { get; init; } = hovering;
    public Tab tab;

    public string? memory;

    private static readonly TimeInterval rest = 1;

    private DispatchWorkItem? waiting;

    private void stop()
    {
        waiting?.cancel();
        waiting = null;
        if ((memory != null))
        {
            memory = null;
        }
    }
}
