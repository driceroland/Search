// Generated from Sources/DevToolsFull/DeveloperScreenshots.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperScreenshot
{
    public static readonly double tallest = 30_000;

    public static readonly double budget = 64_000_000;

    public static CGRect? area(CGPoint from, CGPoint to, CGRect @in)
    {
        var dragged = new CGRect(x: Math.Min(from.x, to.x), y: Math.Min(from.y, to.y), width: Math.Abs((to.x - from.x)), height: Math.Abs((to.y - from.y)));
        var kept = dragged.intersection(@in).integral;
        if (!((!kept.isNull) && (kept.width >= 2) && (kept.height >= 2)))
        {
            return null;
        }
        return kept;
    }
}

internal sealed class DeveloperAreaCapture : NSView
{
    private CGPoint? start;

    private CGPoint? current;

    private Action<CGRect?>? finish;
}

partial class DeveloperToolsSession
{
    private string? pictureHost
    {
        get
        {
            return (DevHost.isPrivate(web) ? null : web?.url?.host());
        }
    }

    private void screenshotFailed()
    {
        message = "Couldn't capture this page";
    }
}
