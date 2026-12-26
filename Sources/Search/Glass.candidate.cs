// Generated from Sources/Search/Glass.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public bool glassy
    {
        get
        {
            return (prefs.glass && (!fullScreen));
        }
    }

    public bool pagesOnGlass
    {
        get
        {
            return (glassy && prefs.glassPages);
        }
    }

    public bool glassUnder
    {
        get
        {
            return (glassy && (!folded));
        }
    }

    public bool columnGlass
    {
        get
        {
            return (glassy && leavingOnGlass);
        }
    }

    public bool columnGround
    {
        get
        {
            return ((!glassUnder) && (!columnGlass));
        }
    }
}

internal static class ClearPages
{
    public static bool on = false;
}

internal record struct GlassGround(SpaceLook? look, bool frosted = false, WashMix? mix = null) : View
{
    public SpaceLook? look { get; init; } = look;
    public Preferences prefs;

    public static readonly double mostTint = 0.31;

    public static readonly double mostGrain = 0.113;
}

internal record struct PanelGround(bool glassy, GlassStyle style, double cornerRadius) : View
{
    public bool glassy { get; init; } = glassy;
    public GlassStyle style { get; init; } = style;
    public double cornerRadius { get; init; } = cornerRadius;
}

private record struct LiquidPanel(double cornerRadius) : NSViewRepresentable
{
    public double cornerRadius { get; init; } = cornerRadius;
    public void updateNSView(NSGlassEffectView view, Context context)
    {
        view.cornerRadius = cornerRadius;
    }
}

private struct FrostedPanel : NSViewRepresentable
{
    public void updateNSView(NSVisualEffectView view, Context context)
    {
    }
}

private record struct BehindWindow(bool holed = false) : NSViewRepresentable
{
    public NSView makeNSView(Context context)
    {
        return (holed ? new GlassPanes() : GlassPanes.pane());
    }
}

internal sealed class GlassPanes : NSView
{
    public static readonly double inset = 16;

    public static readonly TimeInterval calm = 0.3;

    private long settleTicket = 0;

    public CGRect? hole;

    public static void unsettle(NSWindow? window)
    {
        if (!((all.count > 0)))
        {
            return;
        }
        foreach (var glass in all.allObjects)
        {
            glass.unsettle();
        }
    }

    public static string why = "";
}

internal enum GlassStyle
{
    frosted,
    liquid,
}

internal static class GlassStyleRawValues
{
    public static string RawValue(GlassStyle value) => value switch
    {
        GlassStyle.frosted => "frosted",
        GlassStyle.liquid => "liquid",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

private struct LiquidGlass : NSViewRepresentable
{
    public void updateNSView(NSGlassEffectView view, Context context)
    {
    }
}
