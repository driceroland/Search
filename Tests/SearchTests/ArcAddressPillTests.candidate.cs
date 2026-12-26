// Generated from Tests/SearchTests/ArcAddressPillTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ArcAddressPillTests
{
    [global::Xunit.Fact]
    public void testTheArcSwitchLeavesShowOnlyTheSiteAsItWas()
    {
        var prefs = new Preferences();
        var saved = (prefs.arcSidebar, prefs.siteOnlyAddress);
        try
        {
            prefs.siteOnlyAddress = false;
            prefs.arcSidebar = true;
            global::Xunit.Assert.False(prefs.siteOnlyAddress);
            prefs.arcSidebar = false;
            global::Xunit.Assert.False(prefs.siteOnlyAddress);
        }
        finally
        {
            (prefs.arcSidebar, prefs.siteOnlyAddress) = saved;
        }
    }
}
