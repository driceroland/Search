// Generated from Tests/SearchTests/PinDragTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinDragTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    [global::Xunit.Fact]
    public async Task testFirstPinMadeAboveTheRows()
    {
        var browser = makeBrowser(count: 3);
        var t = browser.tabs;
        var window = makeWindow(browser);
        await settle();
        await drag(from: point(x: 70, y: ((Metrics.strip + 14) + 30), @in: window), through: new[] { point(x: 70, y: (Metrics.strip + 4), @in: window), point(x: 70, y: (Metrics.strip - 12), @in: window), point(x: 70, y: (Metrics.strip + 10), @in: window) }, @in: window);
        global::Xunit.Assert.NotNull(t[1].pin);
        ((Action)(() => { var __swiftActual7 = browser.tabs.first?.id; var __swiftExpected7 = t[1].id; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    private NSPoint point(double x, double y, NSWindow @in)
    {
        return new NSPoint(x: x, y: (@in.frame.height - y));
    }
}
