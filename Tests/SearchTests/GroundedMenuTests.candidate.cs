// Generated from Tests/SearchTests/GroundedMenuTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GroundedMenuTests
{
    private Browser browser;

    private readonly string off = "Disable Picture in Picture on This Site";

    private readonly string on = "Enable Picture in Picture on This Site";

    [global::Xunit.Fact]
    public void testTogglesThisSiteOnlyAndBack()
    {
        var page = tab("https://example.com/watch");
        ((Action)(() => { var __swiftActual1 = browser.groundTitle(page); var __swiftExpected1 = off; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        browser.toggleGround(page);
        global::Xunit.Assert.True(Grounded.holds("example.com"));
        ((Action)(() => { var __swiftActual2 = browser.groundTitle(page); var __swiftExpected2 = on; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = browser.groundTitle(tab("https://EXAMPLE.com/other")); var __swiftExpected3 = on; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = browser.groundTitle(tab("https://example.org")); var __swiftExpected4 = off; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        browser.toggleGround(page);
        global::Xunit.Assert.False(Grounded.holds("example.com"));
        ((Action)(() => { var __swiftActual5 = browser.groundTitle(page); var __swiftExpected5 = off; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testNoLineWhereNothingFloats()
    {
        global::Xunit.Assert.Null(browser.groundTitle(tab("https://example.com", shy: true)));
        global::Xunit.Assert.Null(browser.groundTitle(tab("file:///example.html")));
        browser.prefs.floatsOnLeave = false;
        browser.prefs.floatsAway = false;
        global::Xunit.Assert.Null(browser.groundTitle(tab("https://example.com")));
    }

    [global::Xunit.Fact]
    public void testPageMenuItemSwitchesTheSite()
    {
        var page = tab("https://example.com");
        var shown = menu(new[] { "GoBack", "Reload" }, on: page);
        var index = (shown.items.firstIndex((__swiftArg6_0) => (__swiftArg6_0.title == off)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        shown.performActionForItem(at: index);
        global::Xunit.Assert.True(Grounded.holds("example.com"));
        global::Xunit.Assert.True(menu(new[] { "ShowHideMediaControls" }, on: page).items.contains((__swiftArg7_0) => (__swiftArg7_0.title == on)));
        global::Xunit.Assert.False(menu(new[] { "CopyLink" }, on: page).items.contains((__swiftArg8_0) => (__swiftArg8_0.title == on)));
    }
}
