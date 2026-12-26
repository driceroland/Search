// Generated from Sources/DevToolsFull/DeveloperSlider.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperSlider : View
{
    public static readonly long maximumTicks = 10;

    public double value;

    public readonly ClosedRange<double> range;

    public double? step = null;

    public DeveloperSlider(Binding<double> value, ClosedRange<double> @in, double? step = null)
    {
        _value = value;
        this.range = @in;
        this.step = step;
    }

    public static bool showsTicks(ClosedRange<double> range, double? step)
    {
        if (!((step is { } __swiftOptional1) && (__swiftOptional1 > 0)))
        {
            return false;
        }
        return (((((range.upperBound - range.lowerBound)) / __swiftOptional1)).rounded() <= checked((double)(maximumTicks)));
    }

    public static double snap(double value, ClosedRange<double> range, double? step)
    {
        if (!((step is { } __swiftOptional2) && (__swiftOptional2 > 0)))
        {
            return value;
        }
        var snapped = ((range.lowerBound + ((((value - range.lowerBound)) / __swiftOptional2)).rounded)() * __swiftOptional2);
        return Math.Min(Math.Max(snapped, range.lowerBound), range.upperBound);
    }
}
