// Generated from Sources/Search/Stage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

private struct BlankWall : View
{
    public BlankWall() { }

}

internal record struct Page(bool holdsPage = true, double corner = 0, bool squareTop = false, Browser? browser = null) : View
{
    public Tab tab;
}

internal struct Swiping : View
{
    public Pulling pulling;
}

private record struct Disc(Pull pull) : View
{
    public Pull pull { get; init; } = pull;
}

private record struct HistoryList(Pull pull) : View
{
    public Pull pull { get; init; } = pull;
    private static readonly double pitch = 30;
}

internal record struct WebStage(NSView? page, double corner = 0, double top = 0) : NSViewRepresentable
{
    public NSView? page { get; init; } = page;
    public StageView makeNSView(Context context)
    {
        return new StageView();
    }
}

internal sealed class StageView : NSView
{
    private NSKeyValueObservation? homecoming;

    private DateTimeOffset? landingSince;

    private static readonly TimeInterval landingLimit = 2;

    public Action<WKWebView> endFullScreen = (web) => web.evaluateInSearch("if (document.fullscreenElement) document.exitFullscreen(); void 0");

    public Func<bool> keepsWindow = () => Shared.prefs.keepsWindow;

    public Action<WKWebView> bringFront = (web) => web.window?.makeKeyAndOrderFront(null);

    private Dictionary<ObjectIdentifier, CallWatch> calls = new Dictionary<ObjectIdentifier, CallWatch> {  };

    private static bool shouldHold(NSView view)
    {
        return (onCall(view) || inPictureInPicture(view));
    }

    public bool hasHeldPictureInPicture
    {
        get
        {
            return subviews.contains((__swiftArg4_0) => holdsPictureInPicture(__swiftArg4_0));
        }
    }

    public void updateHeld()
    {
        settle();
        superview?.needsLayout = true;
    }

    public double corner = 0;

    private bool cardDriven = false;

    private Func<CGSize>? cardSize;

    private double cardCorner = 0;

    private bool cardSquareTop = false;

    public void clip(CGSize @short, double corner, bool squareTop = false)
    {
        cardDriven = true;
        cardSize = null;
        cardShort = @short;
        cardCorner = corner;
        cardSquareTop = squareTop;
        applyCard();
    }

    private void fitInspectors()
    {
        foreach (var view in subviews)
        {
            fitInspector(view);
        }
    }

    private bool landingOverdue
    {
        get
        {
            if (!((landingSince is { } __swiftOptional16)))
            {
                return false;
            }
            return (DateTimeOffset.UtcNow.timeIntervalSince(__swiftOptional16) >= Self.landingLimit);
        }
    }

    private static bool isPlaceholder(NSView view)
    {
        return new String(describing: type(of: view)).contains("FullScreenPlaceholder");
    }

    private static bool isInspector(NSView view)
    {
        return new String(describing: type(of: view)).hasPrefix("WKInspector");
    }
}

internal sealed class CallWatch : NSObject
{
    private List<string> watching = new List<string> {  };

    private readonly Action changed;
}

internal record struct WindowSetup(Action<NSWindow> ready) : NSViewRepresentable
{
    public Action<NSWindow> ready { get; init; } = ready;
    public NSView makeNSView(Context context)
    {
        return new Probe(ready: ready);
    }

    public void updateNSView(NSView view, Context context)
    {
    }

    private sealed class Probe : NSView
    {
        public readonly Action<NSWindow> ready;
    }
}

internal record struct DragStrip(double reserved = 0, double below = 0, double trailing = 0, double? band = null, Action? onDoubleClick = null, Func<NSMenu?>? menu = null, bool overPage = false, bool moves = true) : NSViewRepresentable
{
    public static bool probingRightClick = false;

    public static bool hover(NSWindow window, NSPoint at)
    {
        return Strip.hover(window, at: at);
    }

    public Strip makeNSView(Context context)
    {
        return new Strip();
    }

    public void updateNSView(Strip view, Context context)
    {
        view.reserved = reserved;
        view.below = below;
        view.trailing = trailing;
        view.band = band;
        view.onDoubleClick = onDoubleClick;
        view.rightMenu = menu;
        view.overPage = overPage;
        view.moves = moves;
    }

    public sealed class Strip : NSView
    {
        public double reserved = 0;

        public double below = 0;

        public double trailing = 0;

        public double? band;

        private bool reservedAt(NSPoint inside)
        {
            if (!(((inside.x < reserved) || (inside.x > (bounds.width - trailing)))))
            {
                return false;
            }
            if (!((band is { } __swiftOptional19)))
            {
                return true;
            }
            return (Math.Abs((inside.y - (bounds.height / 2))) <= (__swiftOptional19 / 2));
        }

        public Action? onDoubleClick;

        public Func<NSMenu?>? rightMenu;

        public bool overPage = false;

        public bool moves = true;

        public List<NSRect> passing = new List<NSRect> {  };

        private bool asking = false;

        private NSPoint? askNext;

        private NSEvent? pressed;

        private bool moved = false;

        private bool over = false;

        private static Dictionary<ObjectIdentifier, long> hovered = new Dictionary<ObjectIdentifier, long> {  };

        private void aim(NSPoint point)
        {
            if (!((window is { } __swiftOptional20)))
            {
                return;
            }
            if (overPage)
            {
                ask(point);
            }
            aimed = point;
            hold(DragStrip.holdsWindow(at: point, @in: __swiftOptional20));
        }

        private NSPoint? aimed;

        private void hold(bool on)
        {
            if (!((window is { } __swiftOptional22) && (on != over)))
            {
                return;
            }
            over = on;
            var id = new ObjectIdentifier(__swiftOptional22);
            var count = Math.Max(0, (((Strip.hovered[id] ?? 0)) + ((on ? 1 : (-1)))));
            Strip.hovered[id] = ((count == 0) ? null : count);
            __swiftOptional22.isMovable = Strip.movable(__swiftOptional22);
        }

        public static bool? titleDrag;

        private record struct Zone(NSPoint? at = null, bool asking = false, NSPoint? asked = null, NSRect? box = null, NSPoint? answered = null)
        {
            public bool holds(NSPoint point)
            {
                return ((box?.contains(point) == true) || (answered != point));
            }
        }

        private static Dictionary<ObjectIdentifier, Zone> zones = new Dictionary<ObjectIdentifier, Zone> {  };

        private static void setHeld(bool on, NSWindow window)
        {
            var id = new ObjectIdentifier(window);
            if (!((on != pageHeld.contains(id))))
            {
                return;
            }
            if (on)
            {
                pageHeld.insert(id);
            }
            else
            {
                pageHeld.remove(id);
            }
            window.isMovable = movable(window);
        }

        public static bool movable(NSWindow window)
        {
            var id = new ObjectIdentifier(window);
            return ((hovered[id] == null) && (!pageHeld.contains)(id));
        }

        public static void releaseForPage(NSWindow? window)
        {
            if (!((window is { } __swiftOptional25)))
            {
                return;
            }
            var id = new ObjectIdentifier(__swiftOptional25);
            zones[id]?.at = null;
            setHeld(false, __swiftOptional25);
        }

        private void aimCursor()
        {
            window?.invalidateCursorRects(@for: this);
        }

        private void handleDoubleClick(NSClickGestureRecognizer recognizer)
        {
            if (!((!moved)))
            {
                return;
            }
            performDoubleClick(at: recognizer.location(@in: this));
        }
    }

    public enum DoubleClick
    {
        newTab,
        zoom,
        minimize,
        nothing,
    }
}

internal sealed class RestingLights : NSView
{
    public List<CGRect> spots = new List<CGRect> {  };

    private NSTrackingArea? tracking;

    public bool over = false;
}
