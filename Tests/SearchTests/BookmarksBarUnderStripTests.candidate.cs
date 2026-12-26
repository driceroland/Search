// Generated from Tests/SearchTests/BookmarksBarUnderStripTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BookmarksBarUnderStripTests
{
    private record struct Case(bool sidebar = false, bool compact = false, bool fullScreen = false, bool lightsInFullScreen = false, double reveal = 0, bool toolbar = false, bool folded = false, bool sideHides = false, bool cards = true);

    [global::Xunit.Fact]
    public async Task testWithTheTabsAcrossTheTopTheBarIsUnderTheirStrip()
    {
        await assertUnderTheStrip(new Case(), "in a window");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheShorterStripToo()
    {
        await assertUnderTheStrip(new Case(compact: true), "shorter strip");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheStripInFullScreen()
    {
        await assertUnderTheStrip(new Case(fullScreen: true), "full screen");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheStripWithTheWindowButtonsBesideTheTabsInFullScreen()
    {
        await assertUnderTheStrip(new Case(fullScreen: true, lightsInFullScreen: true), "full screen, buttons beside the tabs");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheStripWithTheMenuBarDownInFullScreen()
    {
        await assertUnderTheStrip(new Case(fullScreen: true, lightsInFullScreen: true, reveal: 24), "full screen, menu bar down");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheAddressRowWithTheColumnHidden()
    {
        await assertUnderTheAddressRow(new Case(sidebar: true, toolbar: true, folded: true, sideHides: true, cards: false), "column hidden, page edge to edge");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheAddressRowWithTheColumnHiddenAsACard()
    {
        await assertUnderTheAddressRow(new Case(sidebar: true, toolbar: true, folded: true, sideHides: true), "column hidden, page as a card");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheAddressRowWithTheColumnFolded()
    {
        await assertUnderTheAddressRow(new Case(sidebar: true, toolbar: true, folded: true), "column folded away");
    }

    [global::Xunit.Fact]
    public async Task testUnderTheAddressRowBesideTheColumn()
    {
        await assertUnderTheAddressRow(new Case(sidebar: true, toolbar: true), "beside the column, as a card");
        await assertUnderTheAddressRow(new Case(sidebar: true, toolbar: true, cards: false), "beside the column, edge to edge");
    }
}
