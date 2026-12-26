// Generated from Tests/SearchTests/ToolbarTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ToolbarTests
{
    [global::Xunit.Fact]
    public void testSidebarButtonStaysWhileFolded()
    {
        var prefs = new Preferences();
        var saved = prefs.foldButton;
        try
        {
            prefs.foldButton = true;
            global::Xunit.Assert.True(Toolbar.keepsFoldDoor(prefs, folded: true));
            global::Xunit.Assert.False((Toolbar.keepsFoldDoor(prefs, folded: false)), "the column has its own");
            prefs.foldButton = false;
            global::Xunit.Assert.False((Toolbar.keepsFoldDoor(prefs, folded: true)), "off unless the button is asked for");
        }
        finally
        {
            prefs.foldButton = saved;
        }
    }
}
