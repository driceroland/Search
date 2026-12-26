// Generated from Tests/SearchTests/NewTabAfterCurrentTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NewTabAfterCurrentTests
{
    private long? index(Tab.ID? of, Browser @in)
    {
        return @in.tabs.firstIndex((__swiftArg1_0) => (__swiftArg1_0.id == of));
    }

    [global::Xunit.Fact]
    public void testOnCommandTGoesRightAfterTheTabYouAreOn()
    {
        withBrowser(afterCurrent: true, (browser, tabs) => { browser.select(tabs[1]); browser.launch(); ((Action)(() => { var __swiftActual3 = index(of: browser.activeID, @in: browser); var __swiftExpected3 = 2; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))(); ((Action)(() => { var __swiftActual4 = browser.tabs.last?.id; var __swiftExpected4 = tabs.last?.id; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))(); });
    }

    [global::Xunit.Fact]
    public void testAPrivateNewTabFollowsItToo()
    {
        withBrowser(afterCurrent: true, (browser, tabs) => { browser.select(tabs[1]); var shy = browser.newShyTab(); if (!(browser.tabs.contains(where: (__swiftArg7_0) => (__swiftArg7_0.id == shy.id)))) {     return; } ((Action)(() => { var __swiftActual8 = index(of: shy.id, @in: browser); var __swiftExpected8 = 2; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))(); });
    }
}
