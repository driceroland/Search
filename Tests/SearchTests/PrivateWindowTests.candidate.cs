// Generated from Tests/SearchTests/PrivateWindowTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PrivateWindowTests
{
    [global::Xunit.Fact]
    public void testTheSettingIsOffByDefault()
    {
        Store.settings.removeObject(forKey: "tabs.privateWindow");
        global::Xunit.Assert.False(new Preferences().privateTabsInSeparateWindow);
    }

    [global::Xunit.Fact]
    public void testAnExtensionsPageGoesToARegularWindowOnlyFromAPrivateOne()
    {
        global::Xunit.Assert.True(Browser.extensionPageGoesToRegularWindow(privateWindow: true));
        global::Xunit.Assert.False(Browser.extensionPageGoesToRegularWindow(privateWindow: false));
    }
}
