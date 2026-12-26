// Generated from Sources/Search/Split.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct TabSplit
{
    public enum Axis
    {
        horizontal,
        vertical,
    }

    public static class AxisRawValues
    {
        public static string RawValue(Axis value) => value switch
        {
            Axis.horizontal => "horizontal",
            Axis.vertical => "vertical",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static readonly long most = 4;

    public enum Edge
    {
        left,
        right,
        top,
        bottom,
    }

    public static class EdgeRawValues
    {
        public static string RawValue(Edge value) => value switch
        {
            Edge.left => "left",
            Edge.right => "right",
            Edge.top => "top",
            Edge.bottom => "bottom",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public readonly Guid id;

    public List<Tab.ID> tabs;

    public Axis axis;

    public List<long> lanes;

    public List<double> sizes;

    public List<double> across;

    public Tab.ID? focused;

    public TabSplit(Tab.ID left, Tab.ID right, double fraction = 0.5)
    {
        this.init(tabs: new[] { left, right }, sizes: new[] { fraction, (1 - fraction) });
    }

    public Tab.ID left
    {
        get
        {
            return tabs[0];
        }
    }

    public Tab.ID right
    {
        get
        {
            return tabs[(tabs.count - 1)];
        }
    }

    public bool isFull
    {
        get
        {
            return (tabs.count >= TabSplit.most);
        }
    }

    public bool isFlat
    {
        get
        {
            return lanes.allSatisfy((__swiftArg3_0) => (__swiftArg3_0 == 1));
        }
    }

    public bool contains(Tab.ID tab)
    {
        return tabs.contains(tab);
    }

    public List<Tab.ID> others(Tab.ID than)
    {
        return tabs.filter((__swiftArg5_0) => (__swiftArg5_0 != than));
    }

    public void replace(Tab.ID old, Tab.ID with)
    {
        tabs = tabs.map((__swiftArg6_0) => ((__swiftArg6_0 == old) ? with : __swiftArg6_0));
        if ((focused == old))
        {
            focused = with;
        }
    }

    public bool takesWhole(Edge edge)
    {
        return ((!isFull) && ((alongLanes(edge) || isFlat)));
    }

    private List<(List<Tab.ID> pages, List<double> shares)>? lanesGoing(Axis axis)
    {
        if ((tabs.count == 1))
        {
            return new[] { (new[] { tabs[0] }, new[] { 1 }) };
        }
        if ((this.axis == axis))
        {
            return lanes.indices.map((lane) => { var range = places(inLane: lane); return (new Array(tabs[range]), new Array(across[range])); });
        }
        if (!(isFlat))
        {
            return null;
        }
        return new[] { (tabs, ((sizes.count == tabs.count) ? sizes : TabSplit.even(tabs.count))) };
    }

    public void makeEven()
    {
        sizes = TabSplit.even(lanes.count);
        across = lanes.flatMap((count) => new Array(repeating: (1 / Double)(count), count: count));
    }

    public void reverse()
    {
        tabs.reverse();
        lanes.reverse();
        sizes.reverse();
        across.reverse();
    }

    public static double least(long count)
    {
        return ((count <= 2) ? 0.2 : 0.1);
    }

    public static List<double> even(long count)
    {
        return new Array(repeating: (1 / Double)(Math.Max(1, count)), count: count);
    }
}
