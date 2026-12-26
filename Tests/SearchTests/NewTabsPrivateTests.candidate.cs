// Generated from Tests/SearchTests/NewTabsPrivateTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NewTabsPrivateTests
{
    [global::Xunit.Fact]
    public void testTheSettingIsOffByDefault()
    {
        Store.settings.removeObject(forKey: "tabs.newPrivate");
        global::Xunit.Assert.False(new Preferences().newTabsArePrivate);
    }
}
