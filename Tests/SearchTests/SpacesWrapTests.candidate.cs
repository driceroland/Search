// Generated from Tests/SearchTests/SpacesWrapTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpacesWrapTests
{
    [global::Xunit.Fact]
    public void testWrapIsOffUnlessAskedFor()
    {
        withSpaces(2, (browser) => { global::Xunit.Assert.False(browser.prefs.wrapSpaces); global::Xunit.Assert.False(browser.spacesWrap); global::Xunit.Assert.True((browser.drawsPage(after: 1)), "past the last still draws the New Space card"); browser.prefs.wrapSpaces = true; global::Xunit.Assert.True(browser.spacesWrap); global::Xunit.Assert.False((browser.drawsPage(after: 1)), "no card while they go round"); ((Action)(() => { var __swiftActual3 = browser.spaceIndex(1, step: 1); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))(); ((Action)(() => { var __swiftActual4 = browser.spaceIndex(0, step: (-1)); var __swiftExpected4 = 1; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))(); browser.cardComing = true; global::Xunit.Assert.False((browser.spacesWrap), "card on its way stops the loop"); browser.cardComing = false; browser.makingSpace = true; global::Xunit.Assert.False(browser.spacesWrap); browser.makingSpace = false; });
    }

    [global::Xunit.Fact]
    public void testOneSpaceStillOpensTheCard()
    {
        withSpaces(1, (browser) => { browser.prefs.wrapSpaces = true; global::Xunit.Assert.False((browser.spacesWrap), "nothing to go round"); global::Xunit.Assert.True(browser.drawsPage(after: 0)); });
    }
}
