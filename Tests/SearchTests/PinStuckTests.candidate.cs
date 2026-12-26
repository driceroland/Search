// Generated from Tests/SearchTests/PinStuckTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinStuckTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private void callOffIfStillHeld()
    {
        if ((CarryGuard.count > 0))
        {
            CarryGuard.endAll();
        }
    }

    private NSPoint point(double x, double y, NSWindow @in)
    {
        return new NSPoint(x: x, y: (@in.frame.height - y));
    }
}
