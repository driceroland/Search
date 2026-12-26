// Generated from Tests/SearchTests/SidebarPressTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SidebarPressTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private NSWindow makeWindow(Browser browser)
    {
        return makeWindow(root: new SideBar(browser: browser, prefs: browser.prefs), width: browser.prefs.sideWidth, height: 500);
    }

    private NSWindow makeStripWindow(Browser browser)
    {
        return makeWindow(root: new TabBar(browser: browser), width: 900, height: Metrics.strip);
    }

    private NSPoint pillPoint(long index)
    {
        return new NSPoint(x: ((195 + CGFloat)(index) * 185), y: (Metrics.strip / 2));
    }

    private NSPoint rowPoint(long index, NSWindow @in)
    {
        return new NSPoint(x: 70, y: ((((@in.frame.height - Metrics.strip) - 14) - CGFloat)(index) * 30));
    }
}

private record struct ControlsFixture(Action select, Action mute, Action close) : View
{
    public Action select { get; init; } = select;
    public Action mute { get; init; } = mute;
    public Action close { get; init; } = close;
    private bool selected = false;
}
