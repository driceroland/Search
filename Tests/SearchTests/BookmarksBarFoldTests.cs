using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarksBarFoldTests
{
    [Fact]
    public void BarFollowsTheFoldUnlessAddressIsAboveThePage()
    {
        var prefs = new Preferences { ShowBookmarksBar = true };
        Assert.True(prefs.BookmarksBarForTab(false, false));
        Assert.False(prefs.BookmarksBarForTab(true, false));
        prefs.AlwaysShowAddress = true;
        Assert.False(prefs.BookmarksBarForTab(true, false));
        prefs.AddressAbovePage = true;
        Assert.True(prefs.BookmarksBarForTab(true, false));
        prefs.BookmarksNewTabOnly = true;
        Assert.True(prefs.BookmarksBarForTab(true, true));
        Assert.False(prefs.BookmarksBarForTab(true, false));
        prefs.AddressAbovePage = false;
        Assert.True(prefs.BookmarksBarForTab(true, true));
        prefs.Layout = TabLayout.AcrossTop;
        Assert.False(prefs.BookmarksBarForTab(true, true));
        Assert.True(prefs.BookmarksBarForTab(false, true));
        prefs.ShowBookmarksBar = false;
        Assert.False(prefs.BookmarksBarForTab(false, true));
    }

    [Fact]
    public void NoChevronWhenEverythingFitsAndTheOverflowButtonGetsItsOwnRoom()
    {
        Assert.Equal(0, BookmarksBar.fit([], 0));
        Assert.Equal(0, BookmarksBar.fit([65], 56));
        Assert.Equal(3, BookmarksBar.fit([30, 40, 50], 144));
        Assert.Equal(2, BookmarksBar.fit([30, 40, 50], 143.9));
        Assert.Equal(2, BookmarksBar.fit([30, 40, 50], 118));
        Assert.Equal(1, BookmarksBar.fit([30, 40, 50], 117.9));
        Assert.Equal(1, BookmarksBar.fit([30, 40, 50], 76));
        Assert.Equal(0, BookmarksBar.fit([30, 40, 50], 75.99));
    }
}
