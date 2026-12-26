// Generated from Tests/SearchTests/TabShortcutHintTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabShortcutHintTests
{
    [global::Xunit.Fact]
    public void testDefaultAndPersistence()
    {
        var saved = Store.settings.@object(forKey: "tabs.shortcuts");
        try
        {
            Store.settings.removeObject(forKey: "tabs.shortcuts");
            global::Xunit.Assert.False(new Preferences().showsTabShortcuts);
            var prefs = new Preferences();
            prefs.showsTabShortcuts = true;
            global::Xunit.Assert.True(new Preferences().showsTabShortcuts);
        }
        finally
        {
            Store.settings.set(saved, forKey: "tabs.shortcuts");
        }
    }
}
