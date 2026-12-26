// Generated from Tests/SearchTests/CloseKeysTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CloseKeysTests
{
    private Browser browser;

    private Profile profile;

    [global::Xunit.Fact]
    public void testTheLastPageClosesTheWindowOnlyWhenAsked()
    {
        var only = page(0);
        foreach (var other in browser.tabs)
        {
            browser.close(other);
        }
        ((Action)(() => { var __swiftActual1 = browser.tabs.count; var __swiftExpected1 = 1; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.False((browser.prefs.closesWindowWithLastPage), "off unless asked for");
        global::Xunit.Assert.False(browser.closesWindow(withPage: only));
        browser.prefs.closesWindowWithLastPage = true;
        global::Xunit.Assert.True(browser.closesWindow(withPage: only));
        browser.prefs.keepWindowAfterLast = true;
        global::Xunit.Assert.False(browser.prefs.closesWindowWithLastPage);
        global::Xunit.Assert.False(browser.closesWindow(withPage: only));
        browser.prefs.closesWindowWithLastPage = true;
        global::Xunit.Assert.False(browser.prefs.keepWindowAfterLast);
        var pin = new Tab();
        pin.pin = "P";
        pin.home = new URL(@string: "https://pin.example");
        browser.insert(pin, at: 0);
        global::Xunit.Assert.False(browser.closesWindow(withPage: only));
    }

    [global::Xunit.Fact]
    public void testASpacesLastEmptyTabStaysWhileOtherSpacesShow()
    {
        var oldUses = browser.prefs.usesSpaces;
        var oldSpaces = browser.spaces;
        try
        {
            var first = browser.spaceID;
            browser.prefs.usesSpaces = false;
            browser.spaces = new[] { new Space(id: first, name: "First", colour: 1) };
            global::Xunit.Assert.False(browser.keepsEmptyTab);
            browser.prefs.usesSpaces = true;
            global::Xunit.Assert.False((browser.keepsEmptyTab), "one space: the window goes as before");
            browser.spaces.append(new Space(id: Guid.NewGuid(), name: "Second", colour: 2));
            global::Xunit.Assert.True(browser.keepsEmptyTab);
            browser.prefs.usesSpaces = false;
            global::Xunit.Assert.False((browser.keepsEmptyTab), "spaces off: as before");
            browser.prefs.keepWindowAfterLast = true;
            global::Xunit.Assert.True(browser.keepsEmptyTab);
        }
        finally
        {
            browser.prefs.usesSpaces = oldUses;
            browser.spaces = oldSpaces;
        }
    }
}
