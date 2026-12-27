using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class NarrowStripTests
{
    [Fact]
    public void StripAndNavigationPreferencesSurviveRelaunch()
    {
        var prefs = new Preferences { SidebarWidth = 260 };
        Assert.True(prefs.NarrowsToIcons);
        Assert.True(prefs.StripNavigation);
        var legacy = System.Text.Json.JsonSerializer.Deserialize<Preferences>("""{"StripNavigation":false,"Narrowed":true}""")!;
        Assert.True(legacy.StripNavigation && legacy.NarrowStrip);
        Assert.False(prefs.ShowsReading);
        prefs.ShowsReading = true;
        prefs.StripNavigation = false;
        prefs.HoldSidebar(Metrics.narrowLine - 1);
        Assert.True(prefs.IconColumn);
        Assert.True(prefs.NarrowStrip);
        Assert.Equal(Metrics.iconColumn, prefs.ColumnWidth);
        var saved = System.Text.Json.JsonSerializer.Serialize(prefs);
        prefs = System.Text.Json.JsonSerializer.Deserialize<Preferences>(saved)!;
        Assert.True(!prefs.StripNavigation && prefs.NarrowStrip);
        Assert.True(prefs.ShowsReading);
        prefs.Narrowed = false;
        Assert.Equal(260, prefs.ColumnWidth);
        prefs.NarrowsToIcons = false;
        prefs.HoldSidebar(50);
        Assert.False(prefs.IconColumn);
        Assert.Equal(Metrics.sideMin, prefs.ColumnWidth);
    }

    [Fact]
    public void PullToTheThresholdThenOutWithoutAWidthJump()
    {
        Assert.Equal((false, (double?)120), SideBar.held(100, false));
        Assert.Equal((true, (double?)null), SideBar.held(95, true));
        Assert.Equal((false, (double?)120), SideBar.held(96, true));
        Assert.Equal((false, (double?)120), SideBar.held(119, true));
        for (var wanted = 120; wanted <= 200; wanted += 10)
            Assert.Equal((false, (double?)wanted), SideBar.held(wanted, true));
        Assert.Equal((false, (double?)440), SideBar.held(1000, true));
        var origin = Metrics.narrowLine - SideBar.stripPull;
        Assert.True(SideBar.held(origin + 23, true).narrow);
        Assert.False(SideBar.held(origin + 24, true).narrow);
        var prefs = new Preferences { SidebarWidth = 90 };
        Assert.Equal(Metrics.sideMin, prefs.ColumnWidth);
    }

    [Fact]
    public void IconsOnlyIsIndependentOfTheDraggedStrip()
    {
        var prefs = new Preferences { Narrowed = true, Sidebar = SidebarState.Icons };
        Assert.False(prefs.NarrowStrip);
        Assert.True(prefs.IconColumn);
        prefs.Sidebar = SidebarState.Full;
        prefs.Layout = TabLayout.AcrossTop;
        Assert.False(prefs.NarrowStrip);
        Assert.False(prefs.IconColumn);
    }

    [Fact]
    public void ClosingFromTheIconAlwaysExcludesPins()
    {
        var current = new Tab();
        var other = new Tab();
        var prefs = new Preferences { Sidebar = SidebarState.Icons };
        Assert.True(prefs.HasIconClose(current, current));
        Assert.False(prefs.HasIconClose(other, current));
        prefs.IconCloseOnEveryTab = true;
        Assert.True(prefs.HasIconClose(other, current));
        foreach (var pin in new[] { new Tab { Pinned = true }, new Tab { SharedPinUrl = "https://example.test/" } })
            Assert.False(prefs.HasIconClose(pin, pin));
    }
}
