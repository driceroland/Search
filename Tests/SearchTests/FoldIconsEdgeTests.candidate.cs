// Generated from Tests/SearchTests/FoldIconsEdgeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FoldIconsEdgeTests
{
    private Browser? browser;

    private Action? restore;

    [global::Xunit.Fact]
    public void testTheEdgeOpensAndThePointerOverTheColumnKeepsIt()
    {
        global::Xunit.Assert.True(Fold.iconsOpen(opened: false, over: true, distance: 2, width: 52, pressed: 0, holding: false));
        global::Xunit.Assert.True((Fold.iconsOpen(opened: false, over: true, distance: 30, width: 52, pressed: 0, holding: false)), "on a tile: the titles are what the pointer went there for");
        global::Xunit.Assert.False((Fold.iconsOpen(opened: false, over: true, distance: 60, width: 52, pressed: 0, holding: false)), "past the icons, over the page");
        global::Xunit.Assert.False(Fold.iconsOpen(opened: false, over: true, distance: 2, width: 52, pressed: 1, holding: false));
        global::Xunit.Assert.False(Fold.iconsOpen(opened: false, over: false, distance: 2, width: 52, pressed: 0, holding: false));
        global::Xunit.Assert.True(Fold.iconsOpen(opened: true, over: true, distance: 200, width: 240, pressed: 0, holding: false));
        global::Xunit.Assert.False(Fold.iconsOpen(opened: true, over: true, distance: 260, width: 240, pressed: 0, holding: false));
        global::Xunit.Assert.False(Fold.iconsOpen(opened: true, over: false, distance: 100, width: 240, pressed: 0, holding: false));
        global::Xunit.Assert.True((Fold.iconsOpen(opened: true, over: false, distance: 400, width: 240, pressed: 0, holding: true)), "a popover of the column's holds it");
    }
}
