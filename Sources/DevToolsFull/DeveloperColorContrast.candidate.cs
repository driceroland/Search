// Generated from Sources/DevToolsFull/DeveloperColorContrast.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperContrastFix
{
    public record struct Line(string level, double threshold, bool passes, DeveloperCSSColor? fix)
    {
        public string level { get; init; } = level;
        public double threshold { get; init; } = threshold;
        public bool passes { get; init; } = passes;
        public DeveloperCSSColor? fix { get; init; } = fix;
    }

    public static (double aa, double aaa) thresholds(bool large)
    {
        return (large ? (3, 4.5) : (4.5, 7));
    }

    public static readonly string apcaKey = "developerTools.colorPicker.apca";

    public static double apcaThreshold(bool large)
    {
        return (large ? 60 : 75);
    }

    public static string apcaLabel(double lc)
    {
        return ("Lc " + String)(format: "%.1f", lc);
    }

    private static DeveloperCSSColor rounded(DeveloperCSSColor color)
    {
        return new DeveloperCSSColor(red: color.red.rounded(), green: color.green.rounded(), blue: color.blue.rounded(), alpha: color.alpha);
    }

    public static NSColor nsColor(DeveloperCSSColor color)
    {
        return new NSColor(srgbRed: (color.red / 255), green: (color.green / 255), blue: (color.blue / 255), alpha: color.alpha);
    }
}

internal record struct DeveloperContrastDetails(DeveloperCSSColor foreground, DeveloperStyleContrast contrast, Action<DeveloperCSSColor>? apply) : View
{
    public DeveloperCSSColor foreground { get; init; } = foreground;
    public DeveloperStyleContrast contrast { get; init; } = contrast;
    public Action<DeveloperCSSColor>? apply { get; init; } = apply;
    private bool apca = false;
}
