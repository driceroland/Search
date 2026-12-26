// Generated from Sources/Search/Peek.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public Tab? peekPage(Tab @for)
    {
        if ((peekFrom == @for.id))
        {
            return peekTab;
        }
        return parkedPeeks[@for.id]?.last;
    }

    public bool peekInFront
    {
        get
        {
            if (!((peekTab != null)))
            {
                return false;
            }
            if (!(prefs.peekStays && (peekFrom is { } __swiftOptional3)))
            {
                return true;
            }
            return visibleTabIDs.contains(__swiftOptional3);
        }
    }

    public enum PinWay
    {
        stays,
        tab,
        peek,
    }

    public static bool peekable(Uri url)
    {
        return (new[] { "http", "https" }.contains((url.scheme?.lowercased() ?? "")) && (url.host() != null));
    }

    private void putAwayPeekField()
    {
        if (!(editingPeek))
        {
            return;
        }
        editing = false;
        typed = "";
    }

    public void switchPeeks(Tab.ID to)
    {
        if (!((peekFrom != to) && (parkedPeeks[to] != null)))
        {
            return;
        }
        if (!(prefs.peekStays))
        {
            closeParkedPeeks();
            return;
        }
        if ((peekTab != null))
        {
            parkPeek(notify: false);
        }
        restorePeek(@for: to);
    }

    public void closeParkedPeeks()
    {
        if (!((!parkedPeeks.isEmpty)))
        {
            return;
        }
        var pages = parkedPeeks.values.flatMap((__swiftArg14_0) => __swiftArg14_0);
        parkedPeeks.removeAll();
        foreach (var page in pages)
        {
            closePeekPage(page);
        }
        settlePeekMission();
    }

    public void closeAllPeeks()
    {
        closePeek();
        closeParkedPeeks();
    }

    public void openPeekMission()
    {
        if (!((!allPeekPages.isEmpty)))
        {
            return;
        }
        putAwayPeekField();
        peekMission = true;
    }

    public void closePeekMission()
    {
        if (!(peekMission))
        {
            return;
        }
        peekMission = false;
    }

    private void settlePeekMission()
    {
        if (!(peekMission && (peekTab == null) && parkedPeeks.isEmpty))
        {
            return;
        }
        closePeekMission();
    }
}

internal record struct PeekStack(Tab owner, List<Tab> pages)
{
    public Tab owner { get; init; } = owner;
    public List<Tab> pages { get; init; } = pages;
    public Tab.ID id
    {
        get
        {
            return owner.id;
        }
    }
}

internal record struct PeekBadge(double size = 16) : View
{
    public Tab page;
}

internal record struct PeekSkeleton(bool? reducedMotion = null) : View
{
    private bool shown = false;

    private record struct Bones(double width) : View
    {
        public double width { get; init; } = width;
        private View bar(double length, double height)
        {
            return new Capsule().frame(width: Math.Max(0, length), height: height);
        }
    }
}

internal struct PeekSweep : NSViewRepresentable
{
    public SweepView makeNSView(Context context)
    {
        return new SweepView();
    }

    public void updateNSView(SweepView view, Context context)
    {
    }
}
