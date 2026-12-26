// Generated from Sources/DevToolsFull/DeveloperNetworkOverviewWindow.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperNetworkOverviewWindow(DeveloperNetworkTiming timing, double inset, double top) : View
{
    public DeveloperNetworkTiming timing { get; init; } = timing;
    public double inset { get; init; } = inset;
    public double top { get; init; } = top;
    public ClosedRange<double>? window;

    private Drag? drag;

    public static readonly double grip = 5;

    public static readonly double least = 3;
}
