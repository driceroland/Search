using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HomeBackgroundSidebarTests
{
    [Fact]
    public void OffByDefaultAndOnlyBehindABlankSinglePane()
    {
        var prefs = new Preferences();
        Assert.Equal(HomeTheme.Off, HomeBackground.Effective(prefs, false));
        Assert.False(HomeBackground.BehindChrome(prefs, true, true, false));
        prefs.HomeThemeBehindSidebar = true;
        Assert.False(HomeBackground.BehindChrome(prefs, false, true, false));
        Assert.True(HomeBackground.BehindChrome(prefs, true, true, false));
        Assert.False(HomeBackground.BehindChrome(prefs, true, false, false));
        Assert.False(HomeBackground.BehindChrome(prefs, true, true, true));
        Assert.Equal(.55, HomeBackground.ChromeTint);
    }

    [Fact]
    public void ANewImageMustBeReadable()
    {
        var prefs = new Preferences { HomeTheme = HomeTheme.Image };
        Assert.Equal(HomeTheme.Off, HomeBackground.Effective(prefs, false));
        Assert.Equal(HomeTheme.Image, HomeBackground.Effective(prefs, true));
        prefs.HomeTheme = HomeTheme.Off;
        Assert.Equal(HomeTheme.Off, HomeBackground.Effective(prefs, true));
    }

    [Fact]
    public void EarlierWindowsSettingsKeepTheirImageColourAndExplicitGridPreference()
    {
        var prefs = JsonSerializer.Deserialize<Preferences>("""
            {"HomeImage":"saved.png","HomeColor":"#FFEEDD,#ABABAB","HomeBookmarks":false}
            """)!;
        Assert.False(prefs.HomeBookmarks);
        Assert.Null(prefs.HomeTheme);
        Assert.Equal(HomeTheme.Image, HomeBackground.Effective(prefs, true));
        Assert.Equal(HomeTheme.Gradient, HomeBackground.Effective(prefs, false));
        prefs.HomeColor = "#FFEEDD";
        Assert.Equal(HomeTheme.Solid, HomeBackground.Effective(prefs, false));
    }

    [Fact]
    public void ColoursUseTheReleaseDarkeningFactorAndFallback()
    {
        Assert.Equal(((byte)255, (byte)0, (byte)128), HomeBackground.Channels("#FF0080", false));
        Assert.Equal(((byte)107, (byte)0, (byte)54), HomeBackground.Channels("FF0080", true));
        Assert.Equal(((byte)135, (byte)135, (byte)135), HomeBackground.Channels("bad", false));
    }
}
