// Generated from Tests/SearchTests/TabLinksTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabLinksTests
{
    [global::Xunit.Fact]
    public void testOffByDefaultAsInSafari()
    {
        Store.settings.removeObject(forKey: Preferences.tabLinksKey);
        global::Xunit.Assert.False(new Preferences().tabHighlightsLinks);
        global::Xunit.Assert.False((Web.configuration().preferences.tabFocusesLinks), "a new page: Tab goes to fields and buttons");
    }

    [global::Xunit.Fact]
    public void testFoundInSettings()
    {
        foreach (var words in new[] { "tab key", "keyboard navigation", "highlight each item" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg1_0) => (__swiftArg1_0.id == "keys.tabLinks"))), words);
        }
    }
}
