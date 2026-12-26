// Generated from Sources/Search/Trouble.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Trouble(string message, Uri? address, Action? back, Action retry) : View
{
    public string message { get; init; } = message;
    public Action retry { get; init; } = retry;
    private Wording words
    {
        get
        {
            return new Wording(message);
        }
    }
}

private struct ActionButton : View
{
    public readonly string title;

    public readonly string symbol;

    public bool filled = false;

    public readonly Action action;

    private bool hovering = false;

    public ActionButton(string title, string symbol, bool filled = false, Action action)
    {
        this.title = title;
        this.symbol = symbol;
        this.filled = filled;
        this.action = action;
    }
}

private struct Wording
{
    public enum Kind
    {
        refused,
        offline,
        timeout,
        insecure,
        notFound,
        retrying,
        crashed,
        memory,
        captive,
        document,
        other,
    }

    public readonly Kind kind;

    public readonly string lead;

    public readonly string tail;

    public readonly string plain;

    public readonly string? hint;
}

private struct SiteLabel
{
    public readonly string text;

    public readonly bool local;
}

private record struct SquircleOrbit(List<CGPoint> points, double step, double perimeter)
{
    public List<CGPoint> points { get; init; } = points;
    public double step { get; init; } = step;
    public double perimeter { get; init; } = perimeter;
}

internal static class TroubleFile
{
    private static GraphicsContext artContext(GraphicsContext context, CGSize size)
    {
        var context = context;
        var scale = Math.Min((size.width / 320), (size.height / 248));
        context.translateBy(x: (((size.width - (320 * scale))) / 2), y: (((size.height - (248 * scale))) / 2));
        context.scaleBy(x: scale, y: scale);
        return context;
    }
}
