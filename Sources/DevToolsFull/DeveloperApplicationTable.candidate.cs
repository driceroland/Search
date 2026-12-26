// Generated from Sources/DevToolsFull/DeveloperApplicationTable.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperTableLayout
{
    public record struct Order(long column, bool ascending);

    public static Order toggled(Order? order, long column)
    {
        if (!((order is { } __swiftOptional1) && (__swiftOptional1.column == column)))
        {
            return new Order(column: column, ascending: true);
        }
        return new Order(column: column, ascending: (!__swiftOptional1.ascending));
    }

    public static List<double> resized(List<double> widths, long column, double by, double minimum = 30)
    {
        if (!(widths.indices.contains(column)))
        {
            return widths;
        }
        var widths = widths;
        widths[column] = Math.Max(minimum, (widths[column] + by));
        return widths;
    }
}

internal record struct DeveloperTableState(DeveloperTableLayout.Order? order = null, List<double>? widths = null);
