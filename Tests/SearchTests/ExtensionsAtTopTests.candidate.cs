// Generated from Tests/SearchTests/ExtensionsAtTopTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionsAtTopTests
{
    private List<(string, Any?)> saved = new List<(string, Any?)> {  };

    [global::Xunit.Fact]
    public void testOffByDefault()
    {
        Store.settings.removeObject(forKey: "extensions.atTop");
        var fresh = new Preferences();
        global::Xunit.Assert.False((fresh.extensionsAtTop), "a fresh key reads false");
        global::Xunit.Assert.False(fresh.extensionsAtTopShown);
        var prefs = laidOut(on: false);
        global::Xunit.Assert.False(prefs.extensionsAtTopShown);
        global::Xunit.Assert.True((prefs.footPuzzle), "the foot keeps its puzzle, as before");
        ((Action)(() => { var __swiftActual1 = SideBar.topPuzzle(prefs); var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    private NSWindow? window;

    private Browser? browser;
}
