// Generated from Sources/Search/ScrollKept.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ScrollKept(double? offset, Action<double> moved) : NSViewRepresentable
{
    public double? offset { get; init; } = offset;
    public Action<double> moved { get; init; } = moved;
    public ScrollKeeper makeNSView(Context context)
    {
        var keeper = new ScrollKeeper();
        keeper.pending = offset;
        keeper.moved = moved;
        return keeper;
    }

    public void updateNSView(ScrollKeeper keeper, Context context)
    {
        keeper.moved = moved;
    }

    public static void dismantleNSView(ScrollKeeper keeper, void coordinator)
    {
        keeper.stop();
    }
}

internal sealed class ScrollKeeper : NSView
{
    public double? pending;

    public Action<double>? moved;

    private NSObjectProtocol? watching;

    private bool restoring = false;

    private Any? wheel;

    private void clipMoved()
    {
        if (!((!restoring) && (pending == null) && (clip is { } __swiftOptional1)))
        {
            return;
        }
        moved(Math.Max(0, __swiftOptional1.bounds.origin.y));
    }

    public void settle()
    {
        pending = null;
    }

    public void stop()
    {
        if ((watching is { } __swiftOptional2))
        {
            NotificationCenter.@default.removeObserver(__swiftOptional2);
        }
        watching = null;
        if ((wheel is { } __swiftOptional3))
        {
            NSEvent.removeMonitor(__swiftOptional3);
        }
        wheel = null;
        glider.stop();
        clip = null;
    }
}
