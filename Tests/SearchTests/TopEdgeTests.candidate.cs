// Generated from Tests/SearchTests/TopEdgeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TopEdgeTests
{
    [global::Xunit.Fact]
    public void testNothingOutsideFullScreen()
    {
        ((Action)(() => { var __swiftActual1 = FullScreenReveal.inset(fullScreen: false, shown: true, inContent: false, revealAmount: 1, contentTop: 1000, barBottom: 937); var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testNothingWhileTheTitleBarIsAway()
    {
        ((Action)(() => { var __swiftActual2 = FullScreenReveal.inset(fullScreen: true, shown: false, inContent: false, revealAmount: 1, contentTop: 1000, barBottom: 937); var __swiftExpected2 = 0; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: 0, contentTop: 1000, barBottom: 937); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: null, contentTop: 1000, barBottom: 1000); var __swiftExpected4 = 0; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: null, contentTop: 1000, barBottom: 1060); var __swiftExpected5 = 0; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testExactlyWhatCameDown()
    {
        ((Action)(() => { var __swiftActual6 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: 1, contentTop: 1000, barBottom: 937); var __swiftExpected6 = 63; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testFollowsTheSlide()
    {
        ((Action)(() => { var __swiftActual7 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: 0.5, contentTop: 1000, barBottom: 968.4); var __swiftExpected7 = 32; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    [global::Xunit.Fact]
    public void testNeverTwice()
    {
        ((Action)(() => { var __swiftActual8 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: 1, contentTop: 937, barBottom: 937); var __swiftExpected8 = 0; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = FullScreenReveal.inset(fullScreen: true, shown: true, inContent: false, revealAmount: 1, contentTop: 950, barBottom: 937); var __swiftExpected9 = 13; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }

    private sealed class SearchWindow : NSWindow
    {
        public bool simulatedFullScreen = false;
    }

    [global::Xunit.Fact]
    public void testNativeTitleBarIsHiddenOnlyWhileUsingOwnButtonsInFullScreen()
    {
        var browser = new Browser(@record: new WindowRecord());
        var saved = browser.prefs.lightsInFullScreen;
        try
        {
            var parts = (inFullScreen(browser, own: true, restored: false, wrapped: false) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            try
            {
                browser.prefs.lightsInFullScreen = true;
                var titleBar = (parts.reveal.container ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
                parts.reveal.measure();
                global::Xunit.Assert.False(titleBar.isHidden);
                global::Xunit.Assert.False(parts.bar.ignoresMouseEvents);
                parts.window.simulatedFullScreen = true;
                browser.fullScreen = true;
                parts.reveal.measure();
                global::Xunit.Assert.True(titleBar.isHidden);
                global::Xunit.Assert.True(parts.bar.ignoresMouseEvents);
                global::Xunit.Assert.False(parts.window.ignoresMouseEvents);
                global::Xunit.Assert.False(parts.row.isHiddenOrHasHiddenAncestor);
                ((Action)(() => { var __swiftActual11 = browser.revealPush; var __swiftExpected11 = 0; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
                browser.prefs.lightsInFullScreen = false;
                parts.reveal.measure();
                global::Xunit.Assert.False(titleBar.isHidden);
                global::Xunit.Assert.False(parts.bar.ignoresMouseEvents);
                browser.prefs.lightsInFullScreen = true;
                parts.reveal.measure();
                global::Xunit.Assert.True(titleBar.isHidden);
                parts.reveal.leaving();
                global::Xunit.Assert.False(titleBar.isHidden);
                global::Xunit.Assert.False(parts.bar.ignoresMouseEvents);
                parts.reveal.measure();
                global::Xunit.Assert.False(titleBar.isHidden);
            }
            finally
            {
                parts.reveal.leaving();
                parts.window.close();
                parts.bar.close();
            }
        }
        finally
        {
            browser.prefs.lightsInFullScreen = saved;
            browser.closeAll();
        }
    }

    private (NSView, DragStrip.Strip) band()
    {
        var root = new NSView(frame: new NSRect(x: 0, y: 0, width: 800, height: 600));
        var strip = new DragStrip.Strip(frame: new NSRect(x: 0, y: 588, width: 800, height: 12));
        strip.overPage = true;
        root.addSubview(strip);
        return (root, strip);
    }

    [global::Xunit.Fact]
    public void testThePagesScriptParses()
    {
        var script = PageUnder.script(x: 10, y: 5);
        global::Xunit.Assert.True(script.contains("elementFromPoint(x, y)"));
        global::Xunit.Assert.True((script.contains("/\\S/.test")), "the text test's pattern reaches the page unescaped");
        global::Xunit.Assert.True(script.hasSuffix("})(10.0, 5.0)"));
    }
}
