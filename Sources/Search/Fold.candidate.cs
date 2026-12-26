// Generated from Sources/Search/Fold.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public string foldTitle
    {
        get
        {
            return Browser.foldTitle(sidebar: prefs.sidebar, folded: folded, shrinks: prefs.shrinks, icons: prefs.sideIcons);
        }
    }

    public bool columnFloats
    {
        get
        {
            return ((folded && (!frontFillsHere)) && ((asCards || ((prefs.sidebar && prefs.floatingColumn)))));
        }
    }

    public static string foldTitle(bool sidebar, bool folded, bool shrinks, bool icons)
    {
        if (shrinks && (!folded))
        {
            return (icons ? "Show Sidebar Titles" : "Show Sidebar as Icons Only");
        }
        if (sidebar)
        {
            return (folded ? "Show Sidebar" : "Hide Sidebar");
        }
        return (folded ? "Show Tab Bar" : "Hide Tab Bar");
    }

    public static List<CGRect> undrawn(NSView page, CGSize old)
    {
        var size = page.bounds.size;
        List<CGRect> rects = new List<CGRect> {  };
        if ((size.width > old.width))
        {
            rects.append(new CGRect(x: old.width, y: 0, width: (size.width - old.width), height: size.height));
        }
        if ((size.height > old.height))
        {
            var tall = (size.height - old.height);
            rects.append(new CGRect(x: 0, y: (page.isFlipped ? old.height : 0), width: Math.Min(old.width, size.width), height: tall));
        }
        return rects;
    }

    public bool canToggleFloatingSidebar
    {
        get
        {
            return (((prefs.sidebar && folded) && (!frontFillsHere)) && (!isPopup));
        }
    }

    public void toggleFloatingSidebar()
    {
        if (!(canToggleFloatingSidebar))
        {
            return;
        }
        if (dismissFloatingSidebar())
        {
            return;
        }
        floatingSidebarHeld = true;
        if ((!peeking))
        {
            peek(true, fromShortcut: true);
        }
    }

    public bool dismissFloatingSidebar()
    {
        if (!(floatingSidebarHeld))
        {
            return false;
        }
        floatingSidebarHeld = false;
        if (peeking)
        {
            peek(false);
        }
        return true;
    }

    public void peek(bool @out, bool fromShortcut = false)
    {
        if (@out && leavingOnGlass)
        {
            leaveOnGlass(false);
        }
        moveColumn(@out: @out, () => { if (!(((!fromShortcut) || ((this.floatingSidebarHeld && this.canToggleFloatingSidebar))))) {     return; } this.peeking = @out; });
    }

    public bool frontFillsHere
    {
        get
        {
            return (active.map(fillsHere) ?? false);
        }
    }

    public bool covers(NSView page, NSPoint at, bool press = false)
    {
        return (cover(page, at: at, press: press) != null);
    }

    public enum Cover
    {
        over,
        column,
    }
}

internal static class EdgeAsk
{
    private static (ObjectIdentifier window, NSPoint at, NSRect? box)? answer;

    private static (NSPoint point, TimeInterval since)? @out;

    private static (NSWindow window, NSPoint point)? next;

    private static long ticket = 0;

    public static bool late
    {
        get
        {
            if (!((@out is { } __swiftOptional17)))
            {
                return false;
            }
            return ((ProcessInfo.processInfo.systemUptime - __swiftOptional17.since) > Fold.askWait);
        }
    }
}

internal static class OpenMenus
{
    private static long open = 0;

    private static bool watching = false;
}

internal struct Fold : View
{
    public Fold() { }

    public Browser browser;

    public Preferences prefs;

    private DispatchWorkItem? leaving;

    private DispatchWorkItem? arriving;

    private bool inside = false;

    public static readonly double edge = 6;

    public static readonly double hiddenEdge = 28;

    public static readonly double screenEdge = 2;

    public static double hiddenZone(CGRect window, CGRect? screen, List<CGRect> screens, bool right, double at)
    {
        if (!((screen is { } __swiftOptional18)))
        {
            return hiddenEdge;
        }
        return hiddenZone(againstScreen: (againstScreenEdge(window, screen: __swiftOptional18, right: right) && (!screenBeyond)(__swiftOptional18, right: right, at: at, among: screens)));
    }

    public static bool screenBeyond(CGRect screen, bool right, double at, List<CGRect> among)
    {
        var further = new NSPoint(x: (right ? (screen.maxX + 1) : (screen.minX - 1)), y: at);
        return among.contains((__swiftArg19_0) => ((__swiftArg19_0 != screen) && new NSMouseInRect(further, __swiftArg19_0, false)));
    }

    public static double hiddenZone(bool againstScreen)
    {
        return (againstScreen ? screenEdge : hiddenEdge);
    }

    public static readonly double trueEdge = 4;

    public static readonly TimeInterval askWait = 0.25;

    public static bool? edgeComes(double distance, bool? pageHas)
    {
        if (!((distance >= trueEdge)))
        {
            return true;
        }
        if (!((pageHas is { } __swiftOptional20)))
        {
            return null;
        }
        return (!__swiftOptional20);
    }

    public static readonly double overshoot = 48;

    private static readonly TimeInterval flingHold = 0.6;

    private static readonly TimeInterval grace = 0.065;

    public static readonly double fullScreenCorner = 60;

    private static readonly double top = 12;

    public static readonly TimeInterval dwell = 0.05;

    public static bool edgeBrings(long pressed)
    {
        return ((pressed & 1) == 0);
    }

    public static bool iconsOpen(bool opened, bool over, double distance, double width, long pressed, bool holding)
    {
        if (opened)
        {
            return (holding || (((over && (distance >= 0)) && (distance < width))));
        }
        return (((over && (distance >= 0)) && (distance < Metrics.iconColumn)) && edgeBrings(pressed: pressed));
    }

    public static bool rising(NSPoint? from, NSPoint to)
    {
        if (!((from is { } __swiftOptional21)))
        {
            return false;
        }
        return (to.y > __swiftOptional21.y);
    }

    private bool folding
    {
        get
        {
            return (browser.folded && (!browser.frontFillsHere));
        }
    }

    private bool opensIcons
    {
        get
        {
            return ((prefs.edgeOpensIcons && (!browser.folded)) && (!browser.frontFillsHere));
        }
    }

    private bool lightsOff
    {
        get
        {
            return (browser.folded && (!browser.peeking));
        }
    }

    private bool floating
    {
        get
        {
            return browser.columnFloats;
        }
    }

    private CGSize lightsInset
    {
        get
        {
            return Fold.lightsInset(floating: (prefs.sidebar && floating), right: onRight, gap: Metrics.cardGap);
        }
    }

    private double columnOffset
    {
        get
        {
            if (!(lightsOff && (!browser.fadeHeld)))
            {
                return 0;
            }
            return columnAway;
        }
    }

    private double columnAway
    {
        get
        {
            var away = (prefs.columnWidth + ((floating ? Metrics.cardGap : 0)));
            return (onRight ? away : (-away));
        }
    }

    private bool ridesLights
    {
        get
        {
            return ((prefs.sidebar && (!Motion.fadesColumn)) && (!inFullScreen));
        }
    }

    private void resetPending()
    {
        arriving?.cancel();
        arriving = null;
        leaving?.cancel();
        leaving = null;
        inside = false;
    }

    private void watch()
    {
        if ((folding || opensIcons))
        {
            pointer.start(() => follow());
            follow();
        }
        else
        {
            pointer.stop();
        }
    }

    public static bool frontColumn(bool sidebar, bool key, bool main)
    {
        return (sidebar && ((key || main)));
    }

    public static bool flung(NSPoint? from, NSPoint to, CGSize size, bool right)
    {
        if (!((from is { } __swiftOptional25) && (__swiftOptional25.x >= 0) && (__swiftOptional25.x < size.width) && (__swiftOptional25.y >= 0) && (__swiftOptional25.y < size.height)))
        {
            return false;
        }
        var edge = (right ? size.width : 0);
        var past = (right ? (to.x - size.width) : (-to.x));
        if (!((past > 0) && (to.x != __swiftOptional25.x)))
        {
            return false;
        }
        var t = (((edge - __swiftOptional25.x)) / ((to.x - __swiftOptional25.x)));
        var y = (__swiftOptional25.y + (((to.y - __swiftOptional25.y)) * t));
        return ((y >= 0) && (y < size.height));
    }

    public static bool againstScreenEdge(CGRect window, CGRect screen, bool right)
    {
        return (right ? (window.maxX >= (screen.maxX - 1)) : (window.minX <= (screen.minX + 1)));
    }

    private void pass()
    {
        if (!((arriving is { } __swiftOptional30)))
        {
            return;
        }
        __swiftOptional30.cancel();
        this.arriving = null;
    }

    private static long slides = 0;

    public static void reset(NSView bar, bool hidden)
    {
        slides += 1;
        bar.layer?.removeAnimation(forKey: "fold");
        LightsRide.place(bar, offset: 0, hidden: hidden);
    }
}

private record struct LightsRide(double offset, CGSize inset, double away, bool rides) : ViewModifier, Animatable
{
    public double away { get; init; } = away;
    public bool rides { get; init; } = rides;
    public View body(Content content)
    {
        return content.background(new LightsRider(offset: offset, inset: inset, hidden: (Math.Abs(offset) >= (Math.Abs(away) - 0.5)), rides: rides));
    }

    public static void position(NSView bar, CALayer layer, double offset, CGSize inset)
    {
        CATransaction.begin();
        CATransaction.setDisableActions(true);
        var origin = new NSPoint(x: (-inset.width), y: (-inset.height));
        if ((bar.bounds.origin != origin))
        {
            bar.setBoundsOrigin(origin);
        }
        layer.setAffineTransform(new CGAffineTransform(translationX: offset, y: 0));
        CATransaction.commit();
    }
}

private record struct LightsRider(double offset, CGSize inset, bool hidden, bool rides) : NSViewRepresentable
{
    public double offset { get; init; } = offset;
    public CGSize inset { get; init; } = inset;
    public bool hidden { get; init; } = hidden;
    public bool rides { get; init; } = rides;
    public NSView makeNSView(Context context)
    {
        return new Rider();
    }
}

private record struct FoldShadow(double x = 0, double y = 0, bool behind = false, double strength = 1, bool ground = true, double corner = 0) : ViewModifier
{
}

private sealed class Pointer
{
    public bool crossing = false;

    public NSPoint? last;

    public TimeInterval flungUntil = 0;

    public bool edgeHeld = false;

    private Any? local;

    private Any? global;

    private bool accepted = false;

    public void stop()
    {
        if (!(((local != null) || (global != null))))
        {
            return;
        }
        if ((local is { } __swiftOptional38))
        {
            NSEvent.removeMonitor(__swiftOptional38);
        }
        if ((global is { } __swiftOptional39))
        {
            NSEvent.removeMonitor(__swiftOptional39);
        }
        local = null;
        global = null;
        window?.acceptsMouseMovedEvents = accepted;
    }
}

internal record struct LoadingLine(WKWebView? web) : NSViewRepresentable
{
    public WKWebView? web { get; init; } = web;
    public LineView makeNSView(Context context)
    {
        return new LineView();
    }

    public void updateNSView(LineView view, Context context)
    {
        view.watch(web);
    }

    public static void dismantleNSView(LineView view, void coordinator)
    {
        view.watch(null);
    }

    public sealed class LineView : NSView
    {
        private List<NSKeyValueObservation> watched = new List<NSKeyValueObservation> {  };

        public bool shown = false;

        public double fraction = 0;

        private void place(bool animated)
        {
            line.frame = new CGRect(x: 0, y: 0, width: (bounds.width * fraction), height: 2);
        }
    }
}

internal struct TabLoadingLine : View
{
    public Tab tab;
}
