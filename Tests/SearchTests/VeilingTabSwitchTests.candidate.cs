// Generated from Tests/SearchTests/VeilingTabSwitchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class VeilingTabSwitchTests
{
    [global::Xunit.Fact]
    public void testGoingToAnotherTabPutsThePickerAway()
    {
        withBrowser((browser, tabs) => { browser.select(tabs[0]); browser.toggleHiding(); global::Xunit.Assert.True(browser.veiling); browser.select(tabs[1]); global::Xunit.Assert.False(browser.veiling); browser.toggleHiding(); global::Xunit.Assert.True(browser.veiling); });
    }

    [global::Xunit.Fact]
    public void testOnlyThePickingTabEndsThePicking()
    {
        withBrowser((browser, tabs) => { browser.select(tabs[0]); browser.toggleHiding(); browser.select(tabs[1]); browser.toggleHiding(); tabs[0].pickingEnded(); global::Xunit.Assert.True(browser.veiling); tabs[1].pickingEnded(); global::Xunit.Assert.False(browser.veiling); });
    }
}
