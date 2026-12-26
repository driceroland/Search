// Generated from Tests/SearchTests/CloseBothTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CloseBothTests
{
    [global::Xunit.Fact]
    public void testThePageThatHadTheKeysHasThemAgain()
    {
        withBrowser((browser, tabs) => { browser.pair(tabs[2], with: tabs[1], onLeft: false); browser.focusPane(tabs[1]); browser.closeSplit(); browser.reopen(); ((Action)(() => { var __swiftActual1 = browser.active?.address; var __swiftExpected1 = tabs[1].address; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))(); });
    }
}
