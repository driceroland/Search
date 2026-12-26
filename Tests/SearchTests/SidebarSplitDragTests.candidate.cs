// Generated from Tests/SearchTests/SidebarSplitDragTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SidebarSplitDragTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private List<Browser> made()
    {
        return Browsers.all.filter((__swiftArg1_0) => (!before.contains)(new ObjectIdentifier(__swiftArg1_0)));
    }

    private NSPoint rowPoint(long index, NSWindow @in)
    {
        return new NSPoint(x: 70, y: ((((@in.frame.height - Metrics.strip) - 14) - CGFloat)(index) * 28));
    }

    private NSPoint pagePoint(double share, NSWindow @in)
    {
        var side = (@in.frame.width - 600);
        return new NSPoint(x: (side + (600 * share)), y: ((@in.frame.height - Metrics.strip) - 70));
    }
}

private record struct ColumnAndPage(double side) : View
{
    public double side { get; init; } = side;
    public Browser browser;
}
