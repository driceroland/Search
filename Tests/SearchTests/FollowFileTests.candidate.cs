// Generated from Tests/SearchTests/FollowFileTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FollowFileTests
{
    [global::Xunit.Fact]
    public void testAProtectionWrittenFromOutsideWaitsForLaunch()
    {
        var prefs = new Preferences();
        var keys = new[] { "shield", "tabs.address", "sidebar.roomy" };
        try
        {
            Store.settings.set(false, forKey: "shield");
            Store.settings.set(false, forKey: "tabs.address");
            Store.settings.set(true, forKey: "sidebar.roomy");
            prefs.reread();
            global::Xunit.Assert.True(prefs.shielded);
            global::Xunit.Assert.True(prefs.showsAddress);
            global::Xunit.Assert.True(prefs.roomyTabs);
        }
        finally
        {
            keys.forEach(Store.settings.removeObject);
        }
    }
}
