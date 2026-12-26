// Generated from Sources/Search/LiquidTab.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

private struct LiquidTabsKey : EnvironmentKey
{
    public static readonly bool defaultValue = false;
}

internal static class LiquidTab
{
    public static bool glassOnPin(bool liquid, bool pins, bool colours)
    {
        return ((liquid && pins) && (!colours));
    }

    public static readonly double spill = 4;
}

internal record struct LiveLensMark(AnyHashable tab, Anchor<CGRect> anchor)
{
    public AnyHashable tab { get; init; } = tab;
    public Anchor<CGRect> anchor { get; init; } = anchor;
}

internal struct LiveLensKey : PreferenceKey
{
    public static readonly List<LiveLensMark> defaultValue = new List<LiveLensMark> {  };

    public static void reduce(List<LiveLensMark> value, Func<List<LiveLensMark>> nextValue)
    {
        value.append(contentsOf: nextValue());
    }
}

private record struct LensAim(CGRect rect, AnyHashable tab, AnyHashable space)
{
    public CGRect rect { get; init; } = rect;
    public AnyHashable tab { get; init; } = tab;
    public AnyHashable space { get; init; } = space;
}

internal sealed class LensMotion : NSObject
{
    private AnyHashable? tab;

    private AnyHashable? space;

    private CADisplayLink? link;

    private CFTimeInterval last = 0;

    private static readonly double pull = 320.0;

    private static readonly double damping = 27.0;

    public void aim(CGRect rect, AnyHashable tab, AnyHashable space)
    {
        var target = new SIMD4(checked((double)(rect.midX)), checked((double)(rect.midY)), checked((double)(rect.width)), checked((double)(rect.height)));
        var changedTab = ((this.tab != null) && (this.tab != tab));
        var sameSpace = (this.space == space);
        this.tab = tab;
        this.space = space;
        if ((link == null) && (to == target) && settled)
        {
            return;
        }
        to = target;
        if (sameSpace && (changedTab || (link != null)) && (underlay != null) && (!Motion.reduced))
        {
            if ((link == null))
            {
                start();
            }
        }
        else
        {
            settle();
        }
    }

    private void stop()
    {
        link?.invalidate();
        link = null;
    }

    private void step(CADisplayLink link)
    {
        var now = link.timestamp;
        var dt = ((last == 0) ? (1.0 / 120) : Math.Min((1.0 / 30), (now - last)));
        last = now;
        advance(by: dt);
    }

    private void show()
    {
        var frame = new CGRect(x: ((at[0] - at)[2] / 2), y: ((at[1] - at)[3] / 2), width: at[2], height: at[3]);
        var fast = ((((speed[0] * speed)[0] + speed)[1] * speed)[1]).squareRoot();
        var s = Math.Min(0.12, (fast / 10000));
        var moving = Math.Min(1, (fast / 600));
        var stretch = ((Math.Abs(speed[1]) >= Math.Abs(speed[0])) ? new CGSize(width: (1 - (s * 0.6)), height: (1 + s)) : new CGSize(width: (1 + s), height: (1 - (s * 0.6))));
        CATransaction.begin();
        CATransaction.setDisableActions(true);
        underlay?.place(frame, stretch: stretch, opacity: 1);
        overlay?.place(frame, stretch: stretch, opacity: moving);
        CATransaction.commit();
    }
}

private record struct LiquidPane(LensMotion motion, bool over) : NSViewRepresentable
{
    public LensMotion motion { get; init; } = motion;
    public bool over { get; init; } = over;
}

private sealed class LensRoom : NSView
{
    public bool over = false;

    public bool light = false;

    private NSView? pane;

    private CAShapeLayer? rim;

    private readonly double radius = 9;
}
