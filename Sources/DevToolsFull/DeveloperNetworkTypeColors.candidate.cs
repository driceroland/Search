// Generated from Sources/DevToolsFull/DeveloperNetworkTypeColors.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperNetworkTypeColors
{
    public static readonly string key = "developerTools.network.colorCodeResourceTypes";

    public record struct HSL(double hue, double saturation, double lightness)
    {
        public double hue { get; init; } = hue;
        public double saturation { get; init; } = saturation;
        public double lightness { get; init; } = lightness;
    }

    public static Color color(DeveloperRequestKind @for)
    {
        var rgb = hsl(@for: @for).rgb;
        return new Color(red: rgb.red, green: rgb.green, blue: rgb.blue);
    }
}
