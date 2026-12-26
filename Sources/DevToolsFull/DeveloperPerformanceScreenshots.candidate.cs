// Generated from Sources/DevToolsFull/DeveloperPerformanceScreenshots.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceScreenshot(double time, string imageData)
{
    public double time { get; init; } = time;
    public string imageData { get; init; } = imageData;
    public NSImage? image
    {
        get
        {
            return DeveloperPerformanceScreenshots.image(imageData);
        }
    }
}

internal static class DeveloperPerformanceMemory
{
    public static readonly string key = "developerTools.performance.memory";
}

internal static class DeveloperPerformanceCapture
{
    public static readonly string samplesKey = "developerTools.performance.disableJavaScriptSamples";
}

internal static class DeveloperPerformanceScreenshots
{
    public static readonly string key = "developerPerformanceScreenshots";

    private static Dictionary<long, NSImage> cache = new Dictionary<long, NSImage> {  };
}

internal record struct DeveloperPerformanceFilmstrip(DeveloperPerformanceProfile profile) : View
{
    public DeveloperPerformanceProfile profile { get; init; } = profile;
}
