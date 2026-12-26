// Generated from Tests/SearchTests/FoldedColumnDragTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FoldedColumnDragTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private NSPoint rowPoint(long index, NSWindow @in)
    {
        return new NSPoint(x: 70, y: ((((@in.frame.height - Metrics.strip) - 14) - CGFloat)(index) * 28));
    }
}

private struct PageUnderFold : View
{
    public Browser browser;
}
