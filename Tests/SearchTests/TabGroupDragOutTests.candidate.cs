// Generated from Tests/SearchTests/TabGroupDragOutTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabGroupDragOutTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private NSPoint point(double y, NSWindow @in)
    {
        return new NSPoint(x: 70, y: ((@in.frame.height - Metrics.strip) - y));
    }
}
