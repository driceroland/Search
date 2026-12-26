// Generated from Sources/Search/PopoverSide.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PopoverSide
{
    public static readonly double clearance = 52;

    public enum Turn
    {
        none,
        above,
        under,
    }

    public record struct Placement(Turn turn, CGVector move);

    public static double shift(double middle, double low, double high)
    {
        if (!(((high - low) >= (2 * clearance))))
        {
            return 0;
        }
        return (Math.Min(Math.Max(middle, (low + clearance)), (high - clearance)) - middle);
    }

    public static bool strays(CGVector move, CGSize from)
    {
        return ((Math.Abs(move.dx) > (from.width / 2)) || (Math.Abs(move.dy) > (from.height / 2)));
    }

    public static CGVector kept(CGVector move, CGSize on)
    {
        return new CGVector(dx: Math.Min(Math.Max(move.dx, (-(on.width / 2))), (on.width / 2)), dy: Math.Min(Math.Max(move.dy, (-(on.height / 2))), (on.height / 2)));
    }

    public static bool arrow(NSPopover of, bool hidden)
    {
        if (!(of.responds(to: new NSSelectorFromString("setShouldHideAnchor:"))))
        {
            return false;
        }
        of.setValue(hidden, forKey: "shouldHideAnchor");
        return true;
    }
}
