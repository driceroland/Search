using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ToolbarTests
{
    [Fact]
    public void OnlyAboveThePageWithSideTabs()
    {
        var prefs = new Preferences { Layout = TabLayout.Sidebar, AlwaysShowAddress = false };
        Assert.False(prefs.Toolbar);
        prefs.ToggleToolbar();
        Assert.True(prefs.Toolbar && prefs.AlwaysShowAddress && prefs.AddressAbovePage);
        prefs.ToggleToolbar();
        Assert.False(prefs.Toolbar);
        prefs.AlwaysShowAddress = true;
        prefs.Layout = TabLayout.AcrossTop;
        Assert.False(prefs.Toolbar);
        prefs.ToggleToolbar();
        Assert.True(prefs.AlwaysShowAddress);
    }

    [Fact]
    public void SidebarDoorAndWidthFollowPreferences()
    {
        var prefs = new Preferences { ShowSidebarButton = true };
        Assert.True(Toolbar.KeepsFoldDoor(prefs, true));
        Assert.False(Toolbar.KeepsFoldDoor(prefs, false));
        prefs.ShowSidebarButton = false;
        Assert.False(Toolbar.KeepsFoldDoor(prefs, true));
        Assert.Equal(220, prefs.AddressLineWidth);
        prefs.AddressWidthName = "medium";
        Assert.Equal(340, prefs.AddressLineWidth);
        prefs.AddressWidthName = "future-unknown-width";
        Assert.Equal(220, prefs.AddressLineWidth);
    }
}
