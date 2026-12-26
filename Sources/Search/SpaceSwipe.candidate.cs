// Generated from Sources/Search/SpaceSwipe.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class SpaceSwipe
{
    private Any? monitor;

    private Any? buttons;

    private Any? interrupts;

    private Any? pointer;

    private enum Axis
    {
        undecided,
        across,
        along,
    }

    private bool tracking = false;

    private bool gliding = false;

    private bool ignoring = false;

    private bool early = false;

    private long lastStep = 0;

    private List<(CFTimeInterval at, double x)> trail = new List<(CFTimeInterval at, double x)> {  };

    private double? letGoSpeed;

    private CFTimeInterval fingersAt = 0;

    private bool holding = false;

    private double @base = 0;

    private bool fingersDown = false;

    private DispatchWorkItem? landing;

    private double? pulled;

    private CFTimeInterval? headed;

    private bool ringUp = false;

    private DispatchWorkItem? ringCheck;

    public static readonly CFTimeInterval ringWait = 0.2;

    public static readonly double ringSpeed = 500;

    public static readonly double hair = 0.001;

    public static readonly TimeInterval rest = 0.4;

    public static readonly TimeInterval back = 0.2;

    public static double enough(Browser @for)
    {
        return (@for.prefs.sidebar ? 50 : (Metrics.strip * 0.6));
    }

    public static double page(Browser browser)
    {
        return (browser.prefs.sidebar ? browser.prefs.columnWidth : Metrics.strip);
    }

    private bool swiped(double deltaX, NSEvent @event)
    {
        if (!(((new CACurrentMediaTime() - fingersAt) > 0.6)))
        {
            return true;
        }
        return go(((deltaX > 0) ? (-1) : 1), @event);
    }

    public bool feedSwipe(double deltaX, NSEvent carrier, NSWindow @in, NSPoint at)
    {
        fed = (@in, at);
        try
        {
            return swiped(deltaX, carrier);
        }
        finally
        {
            fed = null;
        }
    }

    private long furthest(Browser browser, bool stroke = false)
    {
        if (browser.spacesWrap)
        {
            return (browser.spaces.count - 1);
        }
        return ((((browser.spaces.count > 1) || browser.makingSpace) || stroke) ? browser.spaces.count : (browser.spaces.count - 1));
    }

    public static double toCard(bool alone)
    {
        return (alone ? 3 : 2);
    }

    public static double cardTravel(Browser @for)
    {
        return (toCard(alone: (@for.spaces.count == 1)) * enough)(@for: @for);
    }

    private Guid? beyond(Browser browser, long target)
    {
        if ((target < 0))
        {
            return browser.spaceBeyond((-1));
        }
        if ((target >= browser.spaces.count) && (!browser.makingSpace))
        {
            return browser.spaceBeyond(1);
        }
        return null;
    }

    public static bool rowsStayOut(bool tucked, bool revealing)
    {
        return (tucked && revealing);
    }

    public static double parked(Browser browser, long step)
    {
        return (((-CGFloat)(step) * CGFloat)(Math.Max(4, (browser.spaces.count + 1))) * page)(browser);
    }

    public static void ready(Browser next, long step)
    {
        next.spaceStep = step;
        if (!((!Motion.reduced)))
        {
            return;
        }
        next.spaceSwipe = ((checked((double)(step)) * page)(next) * profileGap);
    }

    public static readonly double profileGap = 0.4;

    public void bring(Browser browser, Guid id, long step)
    {
        var width = SpaceSwipe.page(browser);
        resting = DateTimeOffset.UtcNow.addingTimeInterval(SpaceSwipe.rest);
        lastStep = step;
        browser.spaceStep = step;
        if (!((!browser.prefs.sidebar)))
        {
            return glide(browser, to: id, step: step, width: width);
        }
        browser.spaceComing = id;
        var jumps = (browser.spaces.firstIndex((__swiftArg5_0) => (__swiftArg5_0.id == id)) != browser.spaceIndex(taken(browser), step: step));
        if (jumps)
        {
            browser.mapDrawn.value += 1;
        }
        browser.showAhead(id);
        SwipeGlide.start(browser, to: ((-CGFloat)(step) * width), speed: letGoSpeed, land: () => { if (jumps) {     browser.mapDrawn.value += 1; } browser.spaceComing = null; browser.pageAhead = null; browser.makingSpace = false; browser.switchSpace(to: id); return 0; });
    }

    private void reached()
    {
        if (!((browser is { } __swiftOptional7) && (__swiftOptional7.spaceComing != null) && SwipeGlide.idle && (!fingersDown) && (!tracking)))
        {
            return;
        }
        land(__swiftOptional7);
    }

    private void interrupted()
    {
        if ((browser is { } __swiftOptional8))
        {
            land(__swiftOptional8);
        }
    }

    private long taken(Browser browser)
    {
        return (browser.makingSpace ? browser.spaces.count : ((browser.spaces.firstIndex((__swiftArg10_0) => (__swiftArg10_0.id == browser.spaceID)) ?? 0)));
    }

    public static bool glidesHidden = false;

    private void carry(Browser browser, double to, Action then)
    {
        if (!((!Motion.reduced)))
        {
            return then();
        }
        SwipeGlide.start(browser, to: to, speed: letGoSpeed, done: then);
    }

    public bool feed(NSEvent @event, NSWindow @in, NSPoint at)
    {
        fed = (@in, at);
        try
        {
            return takes(@event);
        }
        finally
        {
            fed = null;
        }
    }

    private (NSWindow window, NSPoint point)? fed;

    private NSWindow? window(NSEvent of)
    {
        return (fed?.window ?? of.window);
    }

    private NSPoint point(NSEvent of)
    {
        return (fed?.point ?? of.locationInWindow);
    }

    private void dropRing()
    {
        pulled = null;
        headed = null;
        ringUp = false;
        ringCheck?.cancel();
        ringCheck = null;
        browser?.cardPull.value = null;
    }

    public bool moved(double along)
    {
        if (!((browser is { } __swiftOptional18)))
        {
            return false;
        }
        return (__swiftOptional18.prefs.sidebar ? moved(dx: along, dy: 0) : moved(dx: 0, dy: along));
    }

    private double oneAtATime(double offset, Browser @in)
    {
        if (!((!@in.makingSpace)))
        {
            return offset;
        }
        var page = SpaceSwipe.page(@in);
        var rest = ((@in.spaceComing == null) ? 0 : ((-CGFloat)(@in.comingSlot) * page));
        var along = (offset - rest);
        var over = (Math.Abs(along) - page);
        if (!((over > 0)))
        {
            return offset;
        }
        var give = SpaceSwipe.oneStepGive(page);
        return (rest + ((((along < 0) ? (-1) : 1)) * ((page + ((give * over) / ((over + give)))))));
    }

    public static double oneStepGive(double page)
    {
        return Math.Min(12, (page * 0.1));
    }

    private double resisted(double travel, Browser @in)
    {
        var here = shown(@in);
        var blocked = ((!@in.spacesWrap) && ((((((travel > 0) && (here == 0)) && (@in.profileBeyond((-1)) == null))) || (((travel < 0) && (here >= furthest(@in, stroke: true)))))));
        return ((blocked ? Self.blockedGive(travel, sidebar: @in.prefs.sidebar) : toCard(travel, @in: @in)) ? (travel * 0.6) : travel);
    }

    private bool toCard(double travel, Browser @in)
    {
        return (((((travel < 0) && (!@in.spacesWrap)) && (!@in.makingSpace)) && (shown(@in) == (@in.spaces.count - 1))) && (beyond(@in, @in.spaces.count) == null));
    }

    public void slide(Browser browser, long to, long from, long? step = null)
    {
        var width = SpaceSwipe.page(browser);
        var step = (step ?? (((to > from) ? 1 : (-1))));
        cardComing(browser, (to == browser.spaces.count));
        if (browser.makingSpace && (to != browser.spaces.count))
        {
            browser.cancelSpaceCreation();
            browser.makingSpace = false;
            if ((browser.spaces[to].id == browser.spaceID) && (browser.active?.isBlank == true))
            {
                browser.askFocus();
            }
            var shift = (checked((double)((browser.spaces.count - taken)(browser))) * width);
            browser.spaceSwipe -= shift;
            SwipeGlide.rebase(by: (-shift));
            @base -= shift;
        }
        var away = checked((double)((-step)));
        browser.spaceStep = step;
        resting = DateTimeOffset.UtcNow.addingTimeInterval(SpaceSwipe.rest);
        lastStep = step;
        if ((to < browser.spaces.count) && (!Motion.reduced))
        {
            bring(browser, browser.spaces[to].id, step: step);
            return;
        }
        land(browser);
        var arrived = () => { var still = new Transaction(); still.disablesAnimations = true; withTransaction(still, () => { if ((to == browser.spaces.count)) {     browser.makingSpace = true; } else {     browser.makingSpace = false;     browser.switchSpace(to: browser.spaces[to].id); } this.cardComing(browser, false); browser.spaceSwipe = 0; }); };
        if (Motion.reduced)
        {
            return arrived();
        }
        SwipeGlide.start(browser, to: (away * width), speed: letGoSpeed, done: arrived);
    }

    private void cardComing(Browser browser, bool on)
    {
        if (!((browser.cardComing != on)))
        {
            return;
        }
        browser.cardComing = on;
        browser.mapDrawn.value += 1;
    }
}

internal record struct NewSpaceCard(bool inline = false) : View
{
    public Browser browser;

    private string name = "";

    private string icon = "briefcase";

    private bool choosing = false;

    private bool shared = true;

    private bool hovering = false;

    private bool typing;

    private bool shown = false;

    private string saying
    {
        get
        {
            return (shared ? "Signed in wherever your other spaces are." : "Its own cookies and sign-ins, starting from none.");
        }
    }

    private void cancel()
    {
        browser.cancelSpaceCreation();
        var back = (browser.spaces.firstIndex((__swiftArg22_0) => (__swiftArg22_0.id == browser.spaceID)) ?? 0);
        SpaceSwipe.shared.slide(browser, to: back, from: browser.spaces.count);
    }
}

internal sealed class CardPull : ObservableObject
{
    public double? value;
}

internal record struct CardRing(Alignment edge) : View
{
    public CardPull pull;
}

private record struct RingFocus(double blur, double scale, double opacity) : ViewModifier
{
    public double blur { get; init; } = blur;
    public double scale { get; init; } = scale;
    public double opacity { get; init; } = opacity;
    public View body(Content content)
    {
        return content.blur(radius: blur).scaleEffect(scale).opacity(opacity);
    }
}

private record struct CardPiece(bool shown, long step) : ViewModifier
{
    public bool shown { get; init; } = shown;
    public long step { get; init; } = step;
}

internal sealed class SwipeOffset : ObservableObject
{
    public double value = 0;
}

internal sealed class SwipeSide : ObservableObject
{
    public long value = 0;
}

internal struct SwipeHides : ViewModifier
{
    public SwipeSide side;
}

internal record struct SwipeCard(Browser browser, long at = 0, double width = 0, bool inline = false) : View
{
    public Browser browser { get; init; } = browser;
    public SwipeSide side;
}

internal record struct SwipeShift(double by = 0, bool across = false, double? park = null) : ViewModifier
{
    public SwipeOffset offset;

    private bool parked
    {
        get
        {
            if (!((park is { } __swiftOptional23)))
            {
                return false;
            }
            return ((offset.value == 0) || (Math.Abs((offset.value + by)) >= __swiftOptional23));
        }
    }

    private double place
    {
        get
        {
            var shift = (offset.value + by);
            if ((park is { } __swiftOptional24) && parked)
            {
                return (4 * __swiftOptional24);
            }
            return (((shift * scale)).rounded() / scale);
        }
    }
}

internal sealed class SwipeGlide : NSObject
{
    private static SwipeGlide? current;

    private readonly Browser browser;

    private double from;

    private double to;

    private readonly double? speed;

    private Func<double>? land;

    private Action? halfway;

    private readonly Action done;

    private CFTimeInterval? began;

    private CFTimeInterval stepped = 0;

    private CADisplayLink? link;

    private Timer? watch;

    public static bool snappy = false;

    private SwipeGlide(Browser browser, double to, double? speed, Func<double>? land, Action? halfway, Action done)
    {
        this.browser = browser;
        from = browser.spaceSwipe;
        this.to = to;
        this.speed = speed;
        this.land = land;
        this.halfway = halfway;
        this.done = done;
    }

    public static long started = 0;

    public static bool idle
    {
        get
        {
            return (current == null);
        }
    }

    public static void pause()
    {
        current?.end();
        current = null;
    }

    private void finish()
    {
        if ((halfway is { } __swiftOptional27))
        {
            this.halfway = null;
            __swiftOptional27();
        }
        if ((land is { } __swiftOptional28))
        {
            this.land = null;
            to = __swiftOptional28();
        }
        browser.spaceSwipe = to;
        done();
    }

    private void end()
    {
        link?.invalidate();
        watch?.invalidate();
    }

    private void frame(CADisplayLink link)
    {
        step(at: link.timestamp);
    }
}

private sealed class NextFrame : NSObject
{
    private static List<NextFrame> waiting = new List<NextFrame> {  };

    private Action? then;

    private CADisplayLink? link;

    private CFTimeInterval? last;

    private void tick(CADisplayLink link)
    {
        var now = new CACurrentMediaTime();
        var frame = Math.Max((link.targetTimestamp - link.timestamp), (1.0 / 120));
        try
        {
            if (!((last is { } __swiftOptional30) && ((now - __swiftOptional30) <= (frame * 1.5))))
            {
                return;
            }
            done();
        }
        finally
        {
            last = now;
        }
    }
}
