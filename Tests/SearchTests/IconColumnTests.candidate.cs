// Generated from Tests/SearchTests/IconColumnTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class IconColumnTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private CGRect corner(CGRect frame)
    {
        return IconTile.crossFrame.offsetBy(dx: frame.minX, dy: frame.minY);
    }

    private NSPoint point(double x, double y, NSWindow window)
    {
        return new NSPoint(x: x, y: (window.frame.height - y));
    }
}
