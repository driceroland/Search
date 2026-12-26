// Generated from Tests/SearchTests/OptionClickTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OptionClickTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    [global::Xunit.Fact]
    public async Task testAPlainClickStillOnlyOpensTheTab()
    {
        var browser = makeBrowser();
        var t = browser.tabs;
        browser.select(t[0]);
        var window = makeColumn(browser);
        await settle();
        await click(rowPoint(2, @in: window), @in: window, option: false);
        ((Action)(() => { var __swiftActual1 = browser.activeID; var __swiftExpected1 = t[2].id; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.True((browser.splits.isEmpty), "no pair");
    }

    [global::Xunit.Fact]
    public async Task testOptionClickAcrossTheTopPutsTheTabBesideThePage()
    {
        var browser = makeBrowser();
        browser.prefs.sidebar = false;
        var t = browser.tabs;
        browser.select(t[0]);
        var window = makeStrip(browser);
        await settle();
        await click(pillPoint(2), @in: window, option: true);
        ((Action)(() => { var __swiftActual3 = browser.split(@for: t[2])?.tabs; var __swiftExpected3 = new[] { t[0].id, t[2].id }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public async Task testOptionClickOnThePinOnScreenStillSplits()
    {
        var browser = makeBrowser();
        var t = browser.tabs;
        browser.pin(t[0]);
        browser.select(t[0]);
        var window = makeColumn(browser);
        await settle();
        await click(new NSPoint(x: 40, y: ((window.frame.height - Metrics.strip) - 17)), @in: window, option: true);
        global::Xunit.Assert.True((browser.activeSplit) is not null, "its page split, as ⌥⌘N splits it");
        global::Xunit.Assert.Null(browser.editingPin);
    }

    private NSWindow makeColumn(Browser browser)
    {
        var window = makeWindow(root: new SideBar(browser: browser, prefs: browser.prefs), width: browser.prefs.sideWidth, height: 500);
        browser.window = window;
        return window;
    }

    private NSWindow makeStrip(Browser browser)
    {
        var window = makeWindow(root: new TabBar(browser: browser), width: 900, height: Metrics.strip);
        browser.window = window;
        return window;
    }

    private NSPoint pillPoint(long index)
    {
        return new NSPoint(x: ((195 + CGFloat)(index) * 150), y: (Metrics.strip / 2));
    }

    private NSPoint rowPoint(long index, NSWindow @in)
    {
        return new NSPoint(x: 70, y: ((((@in.frame.height - Metrics.strip) - 14) - CGFloat)(index) * 30));
    }
}
