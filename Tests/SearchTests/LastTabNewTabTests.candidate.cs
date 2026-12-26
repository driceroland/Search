// Generated from Tests/SearchTests/LastTabNewTabTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LastTabNewTabTests
{
    [global::Xunit.Fact]
    public void testOnAsItComes()
    {
        var store = Store.settings;
        var saved = store.@object(forKey: "tabs.newAfterLast");
        try
        {
            store.removeObject(forKey: "tabs.newAfterLast");
            global::Xunit.Assert.True(new Preferences().newTabAfterLast);
            store.set(false, forKey: "tabs.newAfterLast");
            global::Xunit.Assert.False((new Preferences().newTabAfterLast), "turned off, it stays off");
        }
        finally
        {
            if ((saved is { } __swiftOptional1))
            {
                store.set(__swiftOptional1, forKey: "tabs.newAfterLast");
            }
            else
            {
                store.removeObject(forKey: "tabs.newAfterLast");
            }
        }
    }

    [global::Xunit.Fact]
    public void testTurnedOffAPinIsPicked()
    {
        withPinsAndOneTab(newTabAfterLast: false, (browser, pins, tab) => { browser.closeTab(tab); global::Xunit.Assert.True((browser.active?.pin) is not null, "a pin, as before"); });
    }
}
