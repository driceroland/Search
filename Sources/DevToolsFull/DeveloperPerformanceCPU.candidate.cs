// Generated from Sources/DevToolsFull/DeveloperPerformanceCPU.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperPerformanceCPU
{
    public static readonly string type = "CPUSample";

    public static readonly long limit = 4_000;

    public record struct Sample(double time, double usage, double? main = null, double? workers = null, double? webkit = null, double? other = null, long workerCount = 0)
    {
        public double time { get; init; } = time;
        public double usage { get; init; } = usage;
        public bool hasThreads
        {
            get
            {
                return (main != null);
            }
        }
    }

    public static string percent(double value)
    {
        return (((value >= 10) || (value == 0)) ? new String(format: "%.0f%%", value) : new String(format: "%.1f%%", value));
    }
}
