// Generated from Sources/Search/Design.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Greys(Color wash, Color hover, Color tile, Color pinLive, Color markLive, Color washOnTile, Color hoverOnTile, Color muted, Color faint, bool bold = false)
{
    public Color wash { get; init; } = wash;
    public Color hover { get; init; } = hover;
    public Color tile { get; init; } = tile;
    public Color pinLive { get; init; } = pinLive;
    public Color markLive { get; init; } = markLive;
    public Color washOnTile { get; init; } = washOnTile;
    public Color hoverOnTile { get; init; } = hoverOnTile;
    public Color muted { get; init; } = muted;
    public Color faint { get; init; } = faint;
    public Color tileHover
    {
        get
        {
            return wash;
        }
    }

    public Color hairline
    {
        get
        {
            return (bold ? Self.boldHairline : Self.plainHairline);
        }
    }
}

internal sealed class IncreasedContrast : ObservableObject
{
    public bool on;

    private static bool system
    {
        get
        {
            return (testOverride ?? NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast);
        }
    }

    public void refresh()
    {
        var now = Self.system;
        if ((now != on))
        {
            on = now;
        }
    }
}

internal record struct LiveContrastEdge(double radius) : View
{
    public double radius { get; init; } = radius;
}

internal enum Look
{
    light,
    dark,
    system,
}

internal static class LookRawValues
{
    public static string RawValue(Look value) => value switch
    {
        Look.light => "light",
        Look.dark => "dark",
        Look.system => "system",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class Metrics
{
    public static double strip
    {
        get
        {
            return ((Shared.prefs.compactStrip && (!Shared.prefs.sidebar)) ? 36 : 52);
        }
    }

    public static readonly double cardGap = 8;

    public static readonly double cardRadius = () => { var window = checked((double)(WindowCorners.system)); return ((window > 0) ? Math.Max(0, (window - cardGap)) : 10); }();

    public static readonly double lights = 100;

    public static readonly double helm = (((3 * 26) + (2 * 2)) + 8);

    public static readonly double sideLights = 80;

    public static readonly double sideLightsLeast = 72;

    public static readonly double helmDoors = ((3 * 26) + (2 * 4));

    public static double helm(Preferences prefs)
    {
        var n = checked((double)(prefs.rowHelmDoors));
        return ((n == 0) ? 0 : (((n * 26) + (((n - 1)) * 2)) + 8));
    }

    public static double helmDoors(Preferences prefs)
    {
        var n = checked((double)(prefs.rowHelmDoors));
        return ((n == 0) ? 0 : ((n * 26) + (((n - 1)) * 4)));
    }

    public static readonly double tabWidth = 186;

    public static readonly double tabLead = 11;

    public static readonly double tabTrail = 7;

    public static readonly double tabMark = 15;

    public static readonly double tabSpacing = 6;

    public static readonly double tabSpring = 2;

    public static readonly double tabCloseSlot = 15;

    public static readonly double tabFixed = (((((((tabLead + tabMark) + tabSpacing) + tabSpacing) + tabSpring) + tabSpacing) + tabCloseSlot) + tabTrail);

    public static readonly double tabTitleRoom = 36;

    public static readonly double tabSign = 17;

    public static readonly double tabGlyph = 12;

    public static readonly double tabTitled = (tabFixed + tabTitleRoom);

    public static readonly double tabMinWidth = 36;

    public static bool tabCrossBeside(double span)
    {
        return (span >= 60);
    }

    public static readonly double tabGap = 2;

    public static readonly double pinWidth = 30;

    public static readonly double plusWidth = 30;

    public static readonly double tabRowHold = 40;

    public static readonly double fieldWidth = 560;

    public static readonly double side = 232;

    public static readonly double sideMin = 120;

    public static readonly double narrowLine = (sideMin - 24);

    public static readonly double sideMax = 440;
}

internal static class OwnPageMetrics
{
    public static readonly double edgeMargin = 28;

    public static readonly double listTabCap = 680;

    public static readonly double settingsTabCap = 680;

    public static readonly double settingsColumn = 600;

    public static readonly double listTabLift = 64;

    public static double listWidth(double card, double @in)
    {
        var target = Math.Min(listTabCap, (card + listTabLift));
        var room = Math.Max(0, (@in - (edgeMargin * 2)));
        if (!((room > 0)))
        {
            return card;
        }
        return Math.Min(target, room);
    }

    public static double settingsWidth(double @in)
    {
        var room = Math.Max(0, (@in - (edgeMargin * 2)));
        if (!((room > 0)))
        {
            return settingsColumn;
        }
        return Math.Min(settingsTabCap, Math.Max(settingsColumn, Math.Min(room, settingsTabCap)));
    }
}

internal static class Grip
{
    public static readonly double width = 4;

    public static readonly double rest = 28;

    public static readonly double lit = 40;
}

internal record struct EdgeGrip(bool lit, bool resting = false) : View
{
    public bool lit { get; init; } = lit;
}

internal struct CursorGround : NSViewRepresentable
{
    public NSView makeNSView(Context context)
    {
        return new CursorGroundView();
    }

    public void updateNSView(NSView nsView, Context context)
    {
    }
}

internal sealed class CursorGroundView : NSView
{
    private NSRect lastCursorBounds = NSRect.zero;

    private long cursorResetTicket = 0;
}

internal record struct ResizeEdgeCursor(Action<bool> hover, long release = 0) : NSViewRepresentable
{
    public Action<bool> hover { get; init; } = hover;
    public EdgeCursorView makeNSView(Context context)
    {
        var view = new EdgeCursorView();
        view.hover = hover;
        view.released = release;
        return view;
    }

    public void updateNSView(EdgeCursorView view, Context context)
    {
        view.hover = hover;
        if ((view.released != release))
        {
            view.released = release;
            view.resync();
        }
    }

    public sealed class EdgeCursorView : NSView
    {
        public Action<bool>? hover;

        public long released = 0;

        public bool inside = false;

        public void resync(NSPoint? pointer = null)
        {
            if (!((window is { } __swiftOptional2)))
            {
                return set(false);
            }
            var spot = convert((pointer ?? __swiftOptional2.mouseLocationOutsideOfEventStream), from: null);
            var on = bounds.contains(spot);
            set(on);
            if ((!on))
            {
                letCursorGo();
            }
        }

        public static Func<bool> buttonsDown = () => (NSEvent.pressedMouseButtons != 0);

        public void letCursorGo()
        {
            if (!((!Self.buttonsDown)() && (NSCursor.current == NSCursor.resizeLeftRight)))
            {
                return;
            }
            NSCursor.arrow.set();
        }

        private Timer? watch;
    }
}

internal static class Motion
{
    public static bool reduced
    {
        get
        {
            return (instant || ((testReduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)));
        }
    }

    public static TimeInterval seconds(TimeInterval seconds)
    {
        return (instant ? 0 : seconds);
    }

    public static Animation? timed(Animation animation)
    {
        return (instant ? null : animation);
    }

    public static bool light
    {
        get
        {
            if (!(lightOn))
            {
                return false;
            }
            return (lowPowerMode || (ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue));
        }
    }

    public static bool savingPower
    {
        get
        {
            return (lightOn && lowPowerMode);
        }
    }

    private static bool lightOn
    {
        get
        {
            return Retired.on(lightKey);
        }
    }

    private static bool lowPowerMode
    {
        get
        {
            return (testLowPower ?? ProcessInfo.processInfo.isLowPowerModeEnabled);
        }
    }

    public static readonly double give = 0.97;

    public static (double response, double damping) fold(bool @out)
    {
        return (@out ? (0.14, 0.86) : (0.13, 1));
    }

    public static TimeInterval columnAway
    {
        get
        {
            if (reduced)
            {
                return 0;
            }
            if (fadesColumn)
            {
                return fade;
            }
            return (slide(@out: false) ?? 0.2);
        }
    }

    public static TimeInterval? slide(bool @out)
    {
        if (!(Store.settings.@bool(forKey: slidesKey)))
        {
            return null;
        }
        return (@out ? 0.26 : 0.22);
    }

    public static bool fadesColumn
    {
        get
        {
            return (((!instant) && (slide(@out: true) != null)) && ((testReduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)));
        }
    }

    public static readonly TimeInterval fade = 0.2;

    public static readonly TimeInterval spaceFade = 0.15;
}

internal struct Logomark : Shape
{
    private static readonly string data = "M469.443 0C545.471 0.00013198 607.103 61.6325 607.104 137.66C607.104 213.688 545.471 275.321 469.443 275.321H137.66C61.6323 275.321 0 213.688 0 137.66C0.00016085 61.6325 61.6325 0.000140192 137.66 0H469.443ZM138.104 51.5977C127.234 51.5977 117.512 53.5115 108.938 57.3389C100.518 61.0132 93.8581 66.2188 88.959 72.9551C84.2132 79.5381 81.8398 87.3464 81.8398 96.3789C81.8399 105.258 83.6773 112.607 87.3516 118.425C91.0258 124.089 95.9251 128.682 102.049 132.203C108.173 135.571 114.833 138.327 122.028 140.471L151.652 149.197C158.389 151.188 163.9 154.249 168.187 158.383C172.473 162.516 174.617 168.028 174.617 174.917C174.617 182.572 171.402 188.849 164.972 193.748C158.695 198.494 150.122 200.867 139.252 200.867C132.21 200.867 125.702 199.413 119.731 196.504C113.914 193.442 109.091 189.308 105.264 184.103C101.436 178.744 99.2169 172.697 98.6045 165.961H97.6855L75.4102 171.013C76.3287 180.658 79.697 189.308 85.5146 196.963C91.3322 204.618 98.9103 210.665 108.249 215.104C117.741 219.544 128.076 221.765 139.252 221.765C151.193 221.765 161.68 219.774 170.713 215.794C179.746 211.813 186.711 206.225 191.61 199.029C196.662 191.834 199.188 183.414 199.188 173.769C199.188 164.124 197.352 156.239 193.678 150.115C190.003 143.838 185.104 138.863 178.98 135.188C172.857 131.514 166.044 128.605 158.542 126.462L128.229 117.735C121.799 115.898 116.516 113.219 112.383 109.698C108.402 106.177 106.412 101.354 106.412 95.2305C106.412 88.188 109.168 82.6758 114.68 78.6953C120.344 74.5619 128.152 72.4951 138.104 72.4951C147.901 72.4952 155.939 74.9448 162.216 79.8438C168.493 84.7428 172.397 91.1729 173.928 99.1338H174.847L196.663 93.8525C195.745 85.5853 192.605 78.3131 187.247 72.0361C181.889 65.6061 174.923 60.6306 166.35 57.1094C157.929 53.4351 148.514 51.5977 138.104 51.5977Z";
}

internal record struct Shake(double travel) : GeometryEffect
{
}

internal enum RowGround
{
    own,
    frame,
    card,
}

internal record struct CardEdge(bool on, double corner, double scale = 0) : ViewModifier
{
    public bool on { get; init; } = on;
    public static readonly double shadow = 0.07;

    public static readonly double edge = 0.08;
}

private record struct CardShape(bool on, double corner, double scale = 0, double inset = 0) : InsettableShape
{
    public bool on { get; init; } = on;
    public CardShape inset(double by)
    {
        var shape = this;
        shape.inset += by;
        return shape;
    }
}

internal record struct PixelOffset(CGSize offset, double scale) : GeometryEffect
{
    public ProjectionTransform effectValue(CGSize size)
    {
        double pixel(double x)
        {
            return ((scale > 0) ? (((x * scale)).rounded() / scale) : x);
        }
        return new ProjectionTransform(new CGAffineTransform(translationX: pixel(offset.width), y: pixel(offset.height)));
    }
}

internal record struct CardClip(EdgeInsets card, double corner, double scale, bool on, bool squareTop = false) : ViewModifier, Animatable
{
    public double scale { get; init; } = scale;
    public bool on { get; init; } = on;
    public View body(Content content)
    {
        double pixel(double x)
        {
            return ((scale > 0) ? (((x * scale)).rounded() / scale) : x);
        }
        var across = new CGSize(width: pixel((card.leading + card.trailing)), height: pixel((card.top + card.bottom)));
        return content.background(new Rider(across: (on ? across : null), corner: (on ? Math.Max(0, corner) : 0), squareTop: (on && squareTop)));
    }

    private record struct Rider(CGSize? across, double corner, bool squareTop) : NSViewRepresentable
    {
        public CGSize? across { get; init; } = across;
        public double corner { get; init; } = corner;
        public bool squareTop { get; init; } = squareTop;
        public NSView makeNSView(Context context)
        {
            return new Unseen();
        }
    }
}
