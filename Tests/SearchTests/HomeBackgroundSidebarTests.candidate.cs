// Generated from Tests/SearchTests/HomeBackgroundSidebarTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HomeBackgroundSidebarTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private Action? restorePrefs;

    private NSApplication.ActivationPolicy? activationPolicy;

    [global::Xunit.Fact]
    public void testFindASettingFindsHomeThemeBySidebarAndTranslucent()
    {
        foreach (var query in new[] { "sidebar", "behind", "translucent" })
        {
            var hits = SettingsIndex.find(query);
            global::Xunit.Assert.True((hits.contains((__swiftArg1_0) => (__swiftArg1_0.id == "home.theme"))), $"Find a setting should surface home.theme for '{(query)}'");
        }
    }
}
