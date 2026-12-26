// Generated from Tests/SearchTests/SidebarMergeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SidebarMergeTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    [global::Xunit.Fact]
    public void testTheSecondSwitchNeedsTheFirst()
    {
        var prefs = Shared.prefs;
        var previous = (prefs.splitsOnDrop, prefs.splitsSideBySide);
        try
        {
            prefs.splitsOnDrop = false;
            prefs.splitsSideBySide = true;
            global::Xunit.Assert.False(prefs.dropsOntoTabs);
            global::Xunit.Assert.False((prefs.splitsInOneLine), "side by side needs drops onto tabs on");
            prefs.splitsOnDrop = true;
            global::Xunit.Assert.True(prefs.splitsInOneLine);
            prefs.splitsSideBySide = false;
            global::Xunit.Assert.True(prefs.dropsOntoTabs);
            global::Xunit.Assert.False(prefs.splitsInOneLine);
        }
        finally
        {
            (prefs.splitsOnDrop, prefs.splitsSideBySide) = previous;
        }
    }
}
