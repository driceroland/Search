// Generated from Tests/SearchTests/PinKeyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinKeyTests
{
    [global::Xunit.Fact]
    public void testPinTabPinsASquareAndUnpins()
    {
        withBrowser(rows: true, (browser, tab) => { press("tabs.pin", browser); global::Xunit.Assert.NotNull(tab.pin); global::Xunit.Assert.False((tab.listed), "a square"); press("tabs.pin", browser); global::Xunit.Assert.True((tab.pin) is null, "the same key unpins it"); });
    }

    [global::Xunit.Fact]
    public void testPinTabAsRowPinsARowAndUnpins()
    {
        withBrowser(rows: true, (browser, tab) => { press("tabs.pinRow", browser); global::Xunit.Assert.NotNull(tab.pin); global::Xunit.Assert.True((tab.listed), "a row"); press("tabs.pinRow", browser); global::Xunit.Assert.True((tab.pin) is null, "the same key unpins it"); });
    }

    [global::Xunit.Fact]
    public void testWithRowsOffTheRowsKeyPinsASquare()
    {
        withBrowser(rows: false, (browser, tab) => { press("tabs.pinRow", browser); global::Xunit.Assert.NotNull(tab.pin); global::Xunit.Assert.False((tab.listed), "a square, as every pin is with the rows off"); });
    }
}
