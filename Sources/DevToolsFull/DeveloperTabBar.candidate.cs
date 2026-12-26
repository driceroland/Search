// Generated from Sources/DevToolsFull/DeveloperTabBar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

private record struct DeveloperTabLook(bool selected) : ViewModifier
{
    public bool selected { get; init; } = selected;
    private bool hovering = false;
}

private record struct Strip(bool scrolls) : ViewModifier
{
    public bool scrolls { get; init; } = scrolls;
}
