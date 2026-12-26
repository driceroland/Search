// Generated from Tests/SearchTests/EmptyHalfOpenTabsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class EmptyHalfOpenTabsTests
{
    [global::Xunit.Fact]
    public void testReturnOnTheRowBringsItInToo()
    {
        withBrowser((browser, tabs) => { browser.select(tabs[0]); browser.startSplit(); browser.typed = "notes"; browser.walk(1); browser.submit(); ((Action)(() => { var __swiftActual1 = browser.activeSplit?.tabs; var __swiftExpected1 = new[] { tabs[0].id, tabs[8].id }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))(); });
    }

    [global::Xunit.Fact]
    public void testThePairsOwnPageIsNotOffered()
    {
        withBrowser((browser, tabs) => { browser.select(tabs[0]); browser.startSplit(); browser.typed = "page 1"; global::Xunit.Assert.False((browser.offers.contains((__swiftArg2_0) => (__swiftArg2_0.tab == tabs[0].id))), "already beside it"); });
    }
}
