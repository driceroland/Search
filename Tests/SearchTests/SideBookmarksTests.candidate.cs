// Generated from Tests/SearchTests/SideBookmarksTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SideBookmarksTests
{
    private List<(string, Any?)> saved = new List<(string, Any?)> {  };

    [global::Xunit.Fact]
    public void testOffUnlessAskedForAndOnlyDownASide()
    {
        Store.settings.set(true, forKey: "sidebar");
        var prefs = new Preferences();
        prefs.bookmarksBar = true;
        global::Xunit.Assert.False(prefs.bookmarksInSidebar);
        global::Xunit.Assert.False(prefs.sideBookmarks);
        prefs.bookmarksInSidebar = true;
        global::Xunit.Assert.True(prefs.sideBookmarks);
        global::Xunit.Assert.True((new Preferences().bookmarksInSidebar), "kept");
        prefs.sidebar = false;
        global::Xunit.Assert.False((prefs.sideBookmarks), "with the tabs across the top the bar stays above the page");
    }

    [global::Xunit.Fact]
    public void testTheBarAboveThePageKeepsItsOwnSwitch()
    {
        Store.settings.set(true, forKey: "sidebar");
        var prefs = new Preferences();
        prefs.bookmarksBar = true;
        prefs.bookmarksInSidebar = true;
        prefs.bookmarksInSidebar = false;
        global::Xunit.Assert.True((prefs.bookmarksBar), "turned off, the bar above the page comes back as it was");
    }
}
