// Generated from Tests/SearchTests/RowCarryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class RowCarryTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private bool floating
    {
        get
        {
            return (TabLift.shared.content?.window?.isVisible == true);
        }
    }

    private NSPoint point(double y, NSWindow @in)
    {
        return new NSPoint(x: 70, y: ((@in.frame.height - Metrics.strip) - y));
    }
}
