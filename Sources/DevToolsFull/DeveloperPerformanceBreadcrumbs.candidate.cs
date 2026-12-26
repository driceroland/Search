// Generated from Sources/DevToolsFull/DeveloperPerformanceBreadcrumbs.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceBreadcrumbs
{
    public List<DeveloperFlameWindow> crumbs;

    public long active = 0;

    public DeveloperFlameWindow full
    {
        get
        {
            return crumbs[0];
        }
    }

    public DeveloperFlameWindow current
    {
        get
        {
            return crumbs[active];
        }
    }

    public void reset(ClosedRange<double> full)
    {
        crumbs = new[] { new DeveloperFlameWindow(full) };
        active = 0;
    }

    public DeveloperFlameWindow select(long index)
    {
        if (!(crumbs.indices.contains(index)))
        {
            return current;
        }
        active = index;
        return crumbs[index];
    }

    public string label(long index)
    {
        if (!(crumbs.indices.contains(index)))
        {
            return "";
        }
        var span = DeveloperPerformanceRuler.label((crumbs[index].upper - crumbs)[index].lower);
        return ((index == 0) ? $"Full range ({(span)})" : span);
    }

    private static readonly double slack = 0.000_1;

    public static bool contains(DeveloperFlameWindow outer, DeveloperFlameWindow inner)
    {
        return ((inner.lower >= (outer.lower - slack)) && (inner.upper <= (outer.upper + slack)));
    }

    public static bool same(DeveloperFlameWindow a, DeveloperFlameWindow b)
    {
        return ((Math.Abs((a.lower - b.lower)) <= slack) && (Math.Abs((a.upper - b.upper)) <= slack));
    }
}
