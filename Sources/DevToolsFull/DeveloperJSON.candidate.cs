// Generated from Sources/DevToolsFull/DeveloperJSON.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperMeasure
{
    public static readonly DateFormatter clock = () => { var formatter = new DateFormatter(); formatter.dateFormat = "HH:mm:ss.SSS"; return formatter; }();
}

internal static class DeveloperFormat
{
    public static string bytes(double value)
    {
        var value = Math.Max(0, value);
        if ((value < 1000))
        {
            return (integer(value) + " B");
        }
        var units = new[] { "kB", "MB", "GB", "TB" };
        var scaled = (value / 1000);
        long unit = 0;
        while ((scaled >= 1000) && (unit < (units.count - 1)))
        {
            scaled /= 1000;
            unit += 1;
        }
        return (((((scaled < 100) ? @decimal(scaled, digits: 1) : integer(scaled))) + " ") + units)[unit];
    }

    public static string bytes(long value)
    {
        return bytes(checked((double)(value)));
    }

    public static string megabytes(long bytes)
    {
        return new String(format: "%.1f MB", (checked((double)(bytes)) / 1_000_000));
    }

    public static string span(double milliseconds)
    {
        if (!(milliseconds.isFinite))
        {
            return "-";
        }
        if ((milliseconds == 0))
        {
            return "0";
        }
        if ((milliseconds < 1_000))
        {
            return new String(format: "%.0f ms", milliseconds);
        }
        var seconds = (milliseconds / 1_000);
        if ((seconds < 60))
        {
            return new String(format: "%.2f s", seconds);
        }
        var minutes = (seconds / 60);
        if ((minutes < 60))
        {
            return new String(format: "%.1f min", minutes);
        }
        var hours = (minutes / 60);
        if ((hours < 24))
        {
            return new String(format: "%.1f hrs", hours);
        }
        return new String(format: "%.1f days", (hours / 24));
    }
}
