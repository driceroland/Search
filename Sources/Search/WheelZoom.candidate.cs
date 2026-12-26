// Generated from Sources/Search/WheelZoom.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class WheelZoom
{
    public record struct Notch(bool command, bool otherModifiers, bool precise, bool phased, double deltaY);

    public static readonly double step = 1.1;

    public static double? factor(Notch notch, bool on)
    {
        if (!(on && notch.command && (!notch.otherModifiers) && (!notch.precise) && (!notch.phased) && (notch.deltaY != 0)))
        {
            return null;
        }
        return ((notch.deltaY > 0) ? step : (1 / step));
    }
}
