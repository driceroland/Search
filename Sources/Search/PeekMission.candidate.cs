// Generated from Sources/Search/PeekMission.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

private static class PeekMissionMotion
{
    public static Animation? enter(long order)
    {
        return Motion.settle.map((__swiftArg1_0) => __swiftArg1_0.delay((checked((double)(Math.Min(Math.Max(order, 0), 6))) * 0.022)));
    }

    public static Animation? leave
    {
        get
        {
            return Motion.quick;
        }
    }

    public static double leaveTime
    {
        get
        {
            return (Motion.reduced ? 0 : 0.16);
        }
    }

    public static readonly long vanishSteps = 8;

    public static readonly double vanishStagger = 0.012;

    public static double vanishTotal
    {
        get
        {
            return (Motion.reduced ? 0 : (((0.24 + Double)(vanishSteps) * vanishStagger) + 0.06));
        }
    }
}

private struct PeekMissionCloseAllFrame : PreferenceKey
{
    public static CGRect defaultValue = CGRect.zero;
}

private record struct PeekStackGeometry(CGRect pageRect, double pinch, bool fill, double fillCorner)
{
    public CGRect pageRect { get; init; } = pageRect;
    public double pinch { get; init; } = pinch;
    public bool fill { get; init; } = fill;
    public double fillCorner { get; init; } = fillCorner;
    public double panelW
    {
        get
        {
            return (pageRect.width * 0.82);
        }
    }

    public double panelH
    {
        get
        {
            return (pageRect.height * 0.86);
        }
    }

    public CGSize pageSize
    {
        get
        {
            return new CGSize(width: Math.Max(1, (panelW - 38)), height: Math.Max(1, panelH));
        }
    }

    public double knobScale
    {
        get
        {
            return (1 + (0.04 * pinch));
        }
    }

    public (CGPoint center, double scale, double brightness) transform(long depth)
    {
        if (fill)
        {
            return (new CGPoint(x: pageRect.midX, y: pageRect.midY), 1, 0);
        }
        var step = checked((double)(Math.Min(depth, 4)));
        var offsetX = (21 - (step * 15));
        var offsetY = (step * 15);
        var scale = (knobScale * ((1 - (step * 0.02))));
        var center = new CGPoint(x: ((pageRect.midX + offsetX) - (19 * scale)), y: (pageRect.midY + offsetY));
        return (center, scale, (-(0.02 * Double))(step));
    }

    public CGPoint knobsCenter(double height)
    {
        var scale = knobScale;
        return new CGPoint(x: ((pageRect.midX + 21) + ((((panelW / 2) - 14)) * scale)), y: (pageRect.midY + (((-((panelH / 2) + (height / 2)))) * scale)));
    }
}

internal struct PeekMissionLayout
{
    public record struct Slot(CGRect preview, long order)
    {
        public CGRect preview { get; init; } = preview;
        public long order { get; init; } = order;
    }

    public record struct StackSlot(Tab owner, List<Tab> pages, CGPoint header, double headerWidth, List<CGRect> cards)
    {
        public Tab owner { get; init; } = owner;
        public List<Tab> pages { get; init; } = pages;
        public CGPoint header { get; init; } = header;
        public double headerWidth { get; init; } = headerWidth;
        public List<CGRect> cards { get; init; } = cards;
        public Tab.ID id
        {
            get
            {
                return owner.id;
            }
        }
    }

    public static readonly double cardPad = 8;

    public static readonly double footerHeight = 32;

    public static readonly double headerHeight = 26;

    public static readonly double topSpace = 64;

    public static readonly double bottomSpace = 28;

    public readonly List<StackSlot> stacks;

    public readonly Dictionary<Tab.ID, Slot> slots;

    public readonly CGSize previewSize;

    public readonly double maxScroll;
}

private record struct PeekItem(Tab tab, long depth, long stackOrder, bool isTop, bool isParked, long order)
{
    public Tab tab { get; init; } = tab;
    public long depth { get; init; } = depth;
    public long stackOrder { get; init; } = stackOrder;
    public bool isTop { get; init; } = isTop;
    public bool isParked { get; init; } = isParked;
    public long order { get; init; } = order;
    public Tab.ID id
    {
        get
        {
            return tab.id;
        }
    }
}

internal struct PeekLayer : View
{
    public PeekLayer() { }

    public Browser browser;

    private bool missionMounted = false;

    private bool entered = false;

    private long closeTicket = 0;

    private Tab.ID? hovered;

    private double scrollOffset = 0;

    private bool closingAll = false;

    private long closeAllTicket = 0;

    private CGRect closeAllFrame = CGRect.zero;

    private CGPoint vanishPoint = CGPoint.zero;
}

private record struct PeekLivePage(CGSize baseSize, double corner, double border, double shadowOpacity, double brightness, double scale, double opacity, CGPoint center, double zIndex, bool interactive, bool peekMission, bool entered, bool closingAll, bool isParked, long order) : View
{
    public CGSize baseSize { get; init; } = baseSize;
    public double corner { get; init; } = corner;
    public double border { get; init; } = border;
    public double shadowOpacity { get; init; } = shadowOpacity;
    public double brightness { get; init; } = brightness;
    public double scale { get; init; } = scale;
    public double opacity { get; init; } = opacity;
    public CGPoint center { get; init; } = center;
    public double zIndex { get; init; } = zIndex;
    public bool interactive { get; init; } = interactive;
    public bool peekMission { get; init; } = peekMission;
    public bool entered { get; init; } = entered;
    public bool closingAll { get; init; } = closingAll;
    public bool isParked { get; init; } = isParked;
    public long order { get; init; } = order;
    public Tab tab;
}

private record struct PeekMissionChrome(PeekMissionLayout layout, Tab.ID? hovered, double scroll, bool closingAll, CGPoint vanishPoint) : View
{
    public PeekMissionLayout layout { get; init; } = layout;
    public Tab.ID? hovered { get; init; } = hovered;
    public double scroll { get; init; } = scroll;
    public bool closingAll { get; init; } = closingAll;
    public CGPoint vanishPoint { get; init; } = vanishPoint;
    public Browser browser;
}

private record struct PeekMissionHeader(long count, double maxWidth) : View
{
    public long count { get; init; } = count;
    public double maxWidth { get; init; } = maxWidth;
    public Tab owner;
}

private record struct PeekMissionCardFace(double width, double height, CGSize preview, bool hovered) : View
{
    public double width { get; init; } = width;
    public double height { get; init; } = height;
    public CGSize preview { get; init; } = preview;
    public bool hovered { get; init; } = hovered;
    public Tab page;
}

private record struct PeekMissionControls(PeekMissionLayout layout, bool entered, double scroll, bool closingAll, CGPoint vanishPoint) : View
{
    public PeekMissionLayout layout { get; init; } = layout;
    public bool entered { get; init; } = entered;
    public double scroll { get; init; } = scroll;
    public bool closingAll { get; init; } = closingAll;
    public CGPoint vanishPoint { get; init; } = vanishPoint;
    public Browser browser;

    public Tab.ID? hovered;
}

private struct PeekMissionBack : View
{
    public PeekMissionBack() { }

    public Browser browser;

    private bool hovering = false;
}

private record struct PeekMissionCloseAll(bool closingAll, Action action) : View
{
    public bool closingAll { get; init; } = closingAll;
    public Action action { get; init; } = action;
    private bool hovering = false;

    private bool gulp = false;
}

private struct PeekStackKnobs : View
{
    public Browser browser;
}

private struct PeekKnob : View
{
    public readonly string symbol;

    public readonly string help;

    public readonly Action act;

    private bool hovering = false;

    public PeekKnob(string symbol, string help, Action act)
    {
        this.symbol = symbol;
        this.help = help;
        this.act = act;
    }
}

private record struct PeekMissionWheel(double limit, long windowNumber) : NSViewRepresentable
{
    public double limit { get; init; } = limit;
    public long windowNumber { get; init; } = windowNumber;
    public double offset;

    public Coordinator makeCoordinator()
    {
        return new Coordinator();
    }

    public NSView makeNSView(Context context)
    {
        return new NSView();
    }

    public void updateNSView(NSView view, Context context)
    {
        var coordinator = context.coordinator;
        coordinator.limit = limit;
        coordinator.windowNumber = windowNumber;
        coordinator.offset = Math.Min(Math.Max(0, offset), limit);
        coordinator.apply = (__swiftArg9_0) => { offset = __swiftArg9_0; };
        coordinator.start();
    }

    public static void dismantleNSView(NSView view, Coordinator coordinator)
    {
        coordinator.stop();
    }

    public sealed class Coordinator
    {
        public double limit = 0;

        public long windowNumber = 0;

        public double offset = 0;

        public Action<double>? apply;

        private Any? monitor;

        public void stop()
        {
            if ((monitor is { } __swiftOptional10))
            {
                NSEvent.removeMonitor(__swiftOptional10);
            }
            monitor = null;
        }
    }
}

private record struct PeekMissionPress(double pressed) : ButtonStyle
{
    public double pressed { get; init; } = pressed;
}
