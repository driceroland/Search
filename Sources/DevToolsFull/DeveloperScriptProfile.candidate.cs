// Generated from Sources/DevToolsFull/DeveloperScriptProfile.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperScriptProfile
{
    private record struct Frame
    {
        public readonly Dictionary<string, string> data;
    }

    private record struct Sample(double time, List<Frame> frames)
    {
        public double time { get; init; } = time;
        public List<Frame> frames { get; init; } = frames;
    }

    private record struct Range(Frame frame, double start, double end, long depth)
    {
        public Frame frame { get; init; } = frame;
        public double start { get; init; } = start;
        public long depth { get; init; } = depth;
    }

    public static readonly long rangeLimit = 8_000;
}

internal record struct DeveloperLineProfile
{
    public Dictionary<string, Dictionary<SourceBreakpoint, double>> times = new Dictionary<string, Dictionary<SourceBreakpoint, double>> {  };

    public bool isEmpty
    {
        get
        {
            return times.isEmpty;
        }
    }

    public DeveloperLineProfile()
    {
    }

    public static string label(double ms)
    {
        return new String(format: "%.1f ms", ms);
    }
}
