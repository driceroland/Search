// Generated from Tests/SearchTests/TabTearOffTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TabTearOffTests
{
    private Browser browser;

    private Tab blankRow()
    {
        var blank = new Tab(configuration: Web.configuration(space: browser.spaceID));
        browser.showRow(new[] { blank }, active: blank.id);
        return blank;
    }

    [global::Xunit.Fact]
    public void testLastBlankTabStaysInItsWindow()
    {
        var blank = blankRow();
        global::Xunit.Assert.False(browser.canTearOff(new[] { blank }, to: null));
    }

    [global::Xunit.Fact]
    public void testLastBlankTabCanMoveToAnExistingWindow()
    {
        var blank = blankRow();
        var destination = new Browser(@record: new WindowRecord());
        try
        {
            global::Xunit.Assert.True(browser.canTearOff(new[] { blank }, to: destination));
        }
        finally
        {
            destination.closeAll();
        }
    }
}
