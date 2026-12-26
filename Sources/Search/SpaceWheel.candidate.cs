// Generated from Sources/Search/SpaceWheel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct WheelSteps
{
    public WheelSteps() { }

    public static readonly double smooth = 30;

    public static readonly TimeInterval turn = 0.3;

    public static readonly TimeInterval pace = 0.04;

    private double gathered = 0;

    private TimeInterval lastAt = (-TimeInterval.infinity);

    private TimeInterval steppedAt = (-TimeInterval.infinity);

    private bool spent = false;

    public static double along(double dx, double dy, bool sidebar, bool pen)
    {
        if (!(sidebar))
        {
            return dy;
        }
        if (!((Math.Abs(dx) > Math.Abs(dy))))
        {
            return 0;
        }
        return (pen ? dx : (-dx));
    }

    public static bool sideways(double dx, double dy, bool precise, NSEvent.Phase phase, NSEvent.Phase momentum, bool sidebar, bool overflowing, bool overRun)
    {
        return ((((((!sidebar) && overflowing) && overRun) && (dy != 0)) && (Math.Abs(dy) > Math.Abs(dx))) && isWheel(precise: precise, phase: phase, momentum: momentum));
    }

    public static readonly double notch = 24;

    public static double runOrigin(double at, double by, double content, double shown)
    {
        return Math.Min(Math.Max(0, (at + by)), Math.Max(0, (content - shown)));
    }

    public static bool isWheel(bool precise, NSEvent.Phase phase, NSEvent.Phase momentum)
    {
        return ((!precise) || ((phase.isEmpty && momentum.isEmpty)));
    }

    public long feed(double along, bool notched, bool pen = false, TimeInterval at)
    {
        if (!((along != 0)))
        {
            return 0;
        }
        double way = ((along < 0) ? 1 : (-1));
        var rested = ((at - lastAt) > Self.turn);
        if (pen)
        {
            if (rested)
            {
                spent = false;
                gathered = 0;
            }
            lastAt = at;
            if (!((!spent)))
            {
                return 0;
            }
            if (((gathered * way) < 0))
            {
                gathered = 0;
            }
            gathered += ((way * abs)(along) / ((notched ? 1 : Self.smooth)));
            if (!((Math.Abs(gathered) >= (1 - 1e-9))))
            {
                return 0;
            }
            spent = true;
            gathered = 0;
            return checked((long)(way));
        }
        if ((rested || ((gathered * way) < 0)))
        {
            gathered = 0;
        }
        lastAt = at;
        gathered += (notched ? way : ((way * abs)(along) / Self.smooth));
        if (!((Math.Abs(gathered) >= (1 - 1e-9))))
        {
            return 0;
        }
        gathered = (way * min)((Math.Abs(gathered) - 1), 0.99);
        if (notched)
        {
            if (!(((at - steppedAt) >= Self.pace)))
            {
                return 0;
            }
            steppedAt = at;
        }
        return checked((long)(way));
    }
}

internal static class PenPan
{
    public static bool near = false;

    private static (pid_t pid, bool tablet)? known;

    public static bool isTabletDriver(string name)
    {
        var name = name.lowercased();
        return (name.contains("wacom") || name.contains("tabletdriver"));
    }
}
