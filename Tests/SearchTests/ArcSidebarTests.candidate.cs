// Generated from Tests/SearchTests/ArcSidebarTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ArcSidebarTests
{
    private Any? previousArcSidebar;

    [global::Xunit.Fact]
    public void testArcSidebarDefaultsOffAndPersistsToggle()
    {
        var prefs = new Preferences();
        global::Xunit.Assert.False(prefs.arcSidebar);
        global::Xunit.Assert.False(prefs.usesArcSidebar);
        prefs.arcSidebar = true;
        global::Xunit.Assert.True(Store.settings.@bool(forKey: Preferences.arcSidebarKey));
        var reloaded = new Preferences();
        global::Xunit.Assert.True(reloaded.arcSidebar);
    }
}
