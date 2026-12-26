// Generated from Tests/SearchTests/SwipeBackClosesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SwipeBackClosesTests
{
    private Browser browser;

    private bool oldSplitView = false;

    private bool oldCloseGoesBack = false;

    private bool oldSwipeBackCloses = false;

    [global::Xunit.Fact]
    public void testLinkTabIsArmed()
    {
        var a = tab("A");
        var link = tab("L", from: a);
        browser.prepare(link);
        global::Xunit.Assert.NotNull(link.leave);
    }

    [global::Xunit.Fact]
    public void testTabNoLinkOpenedIsNotArmed()
    {
        var a = tab("A");
        browser.prepare(a);
        global::Xunit.Assert.Null(a.leave);
    }

    [global::Xunit.Fact]
    public void testSwitchOffLeavesItAlone()
    {
        browser.prefs.swipeBackCloses = false;
        var a = tab("A");
        var link = tab("L", from: a);
        browser.prepare(link);
        global::Xunit.Assert.Null(link.leave);
    }

    [global::Xunit.Fact]
    public void testSizedPopupIsNotArmed()
    {
        var a = tab("A");
        var link = tab("L", from: a);
        link.popup = true;
        browser.prepare(link);
        global::Xunit.Assert.Null(link.leave);
    }

    [global::Xunit.Fact]
    public void testPinningDisarms()
    {
        var a = tab("A");
        var link = tab("L", from: a);
        browser.showRow(new[] { a, link }, active: link.id);
        browser.prepare(link);
        global::Xunit.Assert.NotNull(link.leave);
        browser.pin(link);
        global::Xunit.Assert.Null(link.leave);
    }

    [global::Xunit.Fact]
    public void testFlippingTheSwitchReachesOpenTabs()
    {
        var a = tab("A");
        var link = tab("L", from: a);
        browser.showRow(new[] { a, link }, active: link.id);
        browser.prepare(link);
        global::Xunit.Assert.NotNull(link.leave);
        browser.prefs.swipeBackCloses = false;
        RunLoop.main.run(until: DateTimeOffset.UtcNow.addingTimeInterval(0.05));
        global::Xunit.Assert.Null(link.leave);
        browser.prefs.swipeBackCloses = true;
        RunLoop.main.run(until: DateTimeOffset.UtcNow.addingTimeInterval(0.05));
        global::Xunit.Assert.NotNull(link.leave);
    }
}
