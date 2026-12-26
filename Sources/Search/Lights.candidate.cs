// Generated from Sources/Search/Lights.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Lights : NSObject
{
    public static CGPoint centre
    {
        get
        {
            return new CGPoint(x: 26, y: (Metrics.strip / 2));
        }
    }

    private static Dictionary<ObjectIdentifier, Lights> kept = new Dictionary<ObjectIdentifier, Lights> {  };

    public static void refresh(NSWindow? window)
    {
        if (!((window is { } __swiftOptional3)))
        {
            return;
        }
        kept[new ObjectIdentifier(__swiftOptional3)]?.place();
    }

    private Action moved;

    private Func<NSWindow, double> centreX;

    private Func<NSWindow, bool> vertical;

    private Func<NSWindow, double> drop;

    private bool placing = false;

    private bool placedOnce = false;

    private bool heard = false;

    private long retries = 0;

    private readonly double spacing;

    private double band(NSWindow window)
    {
        return (vertical(window) ? (Metrics.iconLights + drop)(window) : Metrics.strip);
    }

    private NSPoint origin(NSButton of, long at, NSView @in, NSWindow window)
    {
        var size = of.frame.size;
        if (vertical(window))
        {
            return new NSPoint(x: (centreX(window) - (size.width / 2)), y: ((@in.bounds.height - (((Lights.stackTop + CGFloat)(at) * spacing))) - (size.height / 2)));
        }
        return new NSPoint(x: (((centreX(window) - (size.width / 2)) + CGFloat)(at) * spacing), y: ((@in.bounds.height - Lights.centre.y) - (size.height / 2)));
    }

    public static readonly double stackTop = 22;

    private void place()
    {
        if ((!placing))
        {
            retries = 0;
        }
        placeOnce();
    }
}
