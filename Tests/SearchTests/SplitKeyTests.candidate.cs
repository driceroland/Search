// Generated from Tests/SearchTests/SplitKeyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SplitKeyTests
{
    [global::Xunit.Fact]
    public void testPressedTwiceIsWhereItStarted()
    {
        withBrowser((browser, tabs) => { browser.select(tabs[0]); press(browser); global::Xunit.Assert.NotNull(browser.activeSplit); browser.focusPane(tabs[0]); press(browser); global::Xunit.Assert.True((browser.activeSplit) is null, "the second press takes the split away"); ((Action)(() => { var __swiftActual1 = browser.activeID; var __swiftExpected1 = tabs[0].id; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))(); });
    }
}
