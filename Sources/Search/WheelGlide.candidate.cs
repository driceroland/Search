// Generated from Sources/Search/WheelGlide.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class WheelGlide : NSObject
{
    public static bool on = false;

    public struct Spring
    {
        public void add(CGVector delta)
        {
            if (((((target.dx - moved.dx)) * delta.dx) < 0))
            {
                target.dx = moved.dx;
                velocity.dx = 0;
            }
            if (((((target.dy - moved.dy)) * delta.dy) < 0))
            {
                target.dy = moved.dy;
                velocity.dy = 0;
            }
            target.dx += delta.dx;
            target.dy += delta.dy;
        }
    }

    private readonly Action<NSEvent> send;

    private CGEvent? template;

    private CADisplayLink? link;

    private Timer? timer;

    private CFTimeInterval last = 0;

    public long steps = 0;

    public WheelGlide(NSView view, Action<NSEvent> send)
    {
        this.view = view;
        this.send = send;
    }

    public void stop()
    {
        link?.invalidate();
        link = null;
        timer?.invalidate();
        timer = null;
        last = 0;
        spring = new Spring();
    }
}
