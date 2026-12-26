// Generated from Sources/Search/DownloadFlight.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class DownloadFlight
{
    public static readonly double duration = 0.6;

    public static readonly double lightDuration = 0.4;

    public static readonly double lift = 90;

    public static readonly double roof = 6;

    public static readonly double fadeIn = 0.2;

    public static readonly double fadeOut = 0.12;

    public static readonly double swell = 1.55;

    public static readonly double landing = 0.5;

    public static readonly double iconSize = 32;

    public static readonly CFTimeInterval pressAge = 2;

    public static readonly double check = (0.16 + 0.9);

    public static readonly double checkFade = 0.16;

    public static readonly double edgeSize = 24;

    public static readonly double edgeInset = 12;

    public static readonly double edgeTravel = 36;

    public static readonly double edgeRoom = (edgeSize + 10);

    public static double duration(bool light)
    {
        return (light ? lightDuration : duration);
    }

    public static double glide(double t)
    {
        return ((t < 0.5) ? (((4 * t) * t) * t) : ((1 - pow)((-((2 * t) + 2)), 3) / 2));
    }

    public static double opacity(double at)
    {
        var coming = (1 - pow)((1 - min)(1, (at / fadeIn)), 2);
        var going = ((at > (1 - fadeOut)) ? (((1 - at)) / fadeOut) : 1);
        return checked((double)(Math.Max(0, Math.Min(coming, going))));
    }
}

internal record struct DownloadTrip(CGPoint from, NSImage icon, double duration, bool edge)
{
    public CGPoint from { get; init; } = from;
    public NSImage icon { get; init; } = icon;
    public double duration { get; init; } = duration;
    public bool edge { get; init; } = edge;
}

internal record struct DownloadFlightLayer(bool onRight) : View
{
    public bool onRight { get; init; } = onRight;
    public Browser browser;

    public FetchGauge gauge;

    private CGPoint edgeCenter(CGSize @in)
    {
        var inset = (DownloadFlight.edgeInset + (DownloadFlight.edgeSize / 2));
        return new CGPoint(x: (onRight ? (@in.width - inset) : inset), y: (@in.height - inset));
    }
}

private struct DownloadsEdge : View
{
    public Browser browser;

    public FetchGauge gauge;
}
