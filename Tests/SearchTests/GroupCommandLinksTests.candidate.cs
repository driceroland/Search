// Generated from Tests/SearchTests/GroupCommandLinksTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GroupCommandLinksTests
{
    [global::Xunit.Fact]
    public void testSwitchIsFindableAndOffByDefault()
    {
        string key = "tabs.groupCommandLinks";
        var saved = Store.settings.@object(forKey: key);
        try
        {
            Store.settings.removeObject(forKey: key);
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.groupsCommandLinks);
            global::Xunit.Assert.True(SettingsIndex.find("command click").contains((__swiftArg1_0) => ((__swiftArg1_0.id == key) && (__swiftArg1_0.within == "tabs.newPlace"))));
            prefs.groupsCommandLinks = true;
            global::Xunit.Assert.True(new Preferences().groupsCommandLinks);
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
        }
    }
}
