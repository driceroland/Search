// Generated from Sources/Search/PinDrop.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PinDrop
{
    public record struct Crossing(Tab.ID tab, Target target)
    {
        public Tab.ID tab { get; init; } = tab;
        public Target target { get; init; } = target;
    }

    public enum Zone
    {
        squares,
        listed,
        loose,
        none,
    }

    public static readonly double gridSlack = 5;

    public static readonly double sideSlack = 10;

    public static long gridSlot(CGPoint point, List<CGRect> cells)
    {
        double distance(CGRect cell)
        {
            return hypot((cell.midX - point.x), (cell.midY - point.y));
        }
        return (cells.indices.min((__swiftArg1_0, __swiftArg1_1) => (distance(cells[__swiftArg1_0]) < distance(cells[__swiftArg1_1]))) ?? 0);
    }

    public static long looseInsertion(long slot, long carrying)
    {
        return ((slot > carrying) ? (slot + 1) : slot);
    }

    public static long looseSlot(long insertion, long carrying)
    {
        return ((insertion > carrying) ? (insertion - 1) : insertion);
    }
}

internal sealed class ColumnFrames
{
    public CGRect? grid;

    public CGRect? listed;

    public CGRect rows = CGRect.zero;

    public double columnTop = 0;
}

internal record struct PinGhost(double width, double height) : View
{
    public double width { get; init; } = width;
    public double height { get; init; } = height;
    public Tab tab;

    private double scale
    {
        get
        {
            return Math.Min(width, height);
        }
    }
}

internal record struct RowGhost(double height, double size) : View
{
    public double height { get; init; } = height;
    public double size { get; init; } = size;
    public Tab tab;
}
