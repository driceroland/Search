// Generated from Sources/DevToolsFull/DeveloperPerformanceInsightsPage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperPerformanceInsightsPage
{
    public static readonly long limit = 400_000;

    public record struct Image(string src, double naturalWidth, double naturalHeight, double displayedWidth, double displayedHeight)
    {
        public string src { get; init; } = src;
        public double naturalWidth { get; init; } = naturalWidth;
        public double naturalHeight { get; init; } = naturalHeight;
        public double displayedWidth { get; init; } = displayedWidth;
        public double displayedHeight { get; init; } = displayedHeight;
    }

    public record struct FontFace(string family, string display, List<string> urls)
    {
        public string family { get; init; } = family;
        public string display { get; init; } = display;
        public List<string> urls { get; init; } = urls;
    }

    private static double number(Any? value)
    {
        return (DeveloperProtocolValue.measure(value) ?? 0);
    }

    public record struct CharsetMeta(string charset, long end)
    {
        public string charset { get; init; } = charset;
        public long end { get; init; } = end;
    }
}
