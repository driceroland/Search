// Generated from Tests/SearchTests/ColumnCarryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ColumnCarryTests
{
    private (bool sidebar, SidebarPosition side, bool? motion)? kept;

    private (Browser, WindowSlot) shown(bool full = true)
    {
        var browser = new Browser(@record: new WindowRecord());
        var window = new OneWindowFullScreenTests.Stand(false, full: full);
        var slot = new WindowSlot(browser);
        window.contentView = slot;
        slot.frame = new NSRect(x: 0, y: 0, width: 800, height: 600);
        slot.shown.first?.frame = slot.bounds;
        browser.window = window;
        browser.columnRows = null;
        addTeardownBlock(() => ColumnCarry.cancel(@in: slot));
        return (browser, slot);
    }

    private CALayer? picture(WindowSlot slot)
    {
        return overlays(slot).first?.sublayers?.first((__swiftArg3_0) => (__swiftArg3_0.animation(forKey: "carry") != null));
    }

    [global::Xunit.Fact]
    public void testRowsStayOutOnlyWhileATradesLeavingViewShows()
    {
        global::Xunit.Assert.True(SpaceSwipe.rowsStayOut(tucked: true, revealing: true));
        global::Xunit.Assert.False(SpaceSwipe.rowsStayOut(tucked: true, revealing: false));
        global::Xunit.Assert.False(SpaceSwipe.rowsStayOut(tucked: false, revealing: true));
    }
}
