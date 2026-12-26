// Generated from Sources/Search/IconBackdrop.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class IconBackdrop
{
    public enum Kind
    {
        light,
        dark,
    }

    public static readonly double lightGround = 0.86;

    public static readonly double darkGround = 0.035;

    public static readonly double least = 1.9;

    public static readonly double readable = 0.03;

    public static readonly double ownGround = 0.8;

    public record struct Shade(double mean, double lightShare, double darkShare, double cover = 0)
    {
        public double mean { get; init; } = mean;
        public double lightShare { get; init; } = lightShare;
        public double darkShare { get; init; } = darkShare;
    }

    public static double contrast(double a, double b)
    {
        return (((Math.Max(a, b) + 0.05)) / ((Math.Min(a, b) + 0.05)));
    }

    public static long measured = 0;

    private sealed class Box : NSObject
    {
        public readonly Shade? value;

        public Box(Shade? value)
        {
            this.value = value;
        }
    }

    private static byte borderKey = 0;

    public static long bordersMade = 0;
}

internal record struct IconPlate(NSImage icon, double size) : View
{
    public NSImage icon { get; init; } = icon;
    public double size { get; init; } = size;
}
