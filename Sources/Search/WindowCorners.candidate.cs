// Generated from Sources/Search/WindowCorners.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public bool squareCorners
    {
        get
        {
            return ((((prefs.squareFolded && prefs.sidebar) && (!isPopup)) && (!fullScreen)) && ((folded || foldingAway)));
        }
    }
}

internal static class WindowCorners
{
    private static readonly double flat = 0.01;

    private static readonly TimeInterval duration = 0.18;

    private static Dictionary<ObjectIdentifier, double> natural = new Dictionary<ObjectIdentifier, double> {  };

    private static Dictionary<ObjectIdentifier, Timer> walks = new Dictionary<ObjectIdentifier, Timer> {  };

    public static double radius(NSWindow of)
    {
        if (!(of.responds(to: getter)))
        {
            return 0;
        }
        return unsafeBitCast(of.method(@for: getter), to: Get.self)(of, getter);
    }

    private static void apply(double radius, NSWindow to)
    {
        unsafeBitCast(to.method(@for: setter), to: Set.self)(to, setter, radius);
    }
}
