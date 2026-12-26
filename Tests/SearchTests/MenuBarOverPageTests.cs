using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class MenuBarOverPageTests
{
    [Fact]
    public void OverlayIsOffByDefaultAndUsesTheReleasePreferenceKey()
    {
        Assert.False(Preferences.FreshInstall().MenuBarOverPage);
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.MenuBarOverPage);
        var prefs = JsonSerializer.Deserialize<Preferences>("""{"window.menuBarOver":true}""")!;
        Assert.True(prefs.MenuBarOverPage);
        using var saved = JsonDocument.Parse(JsonSerializer.Serialize(prefs));
        Assert.True(saved.RootElement.GetProperty("window.menuBarOver").GetBoolean());
    }

    [Theory]
    [InlineData(0, false, false, 0)]
    [InlineData(32, false, false, 32)]
    [InlineData(32, true, false, 0)]
    [InlineData(32, false, true, 0)]
    [InlineData(32, true, true, 0)]
    public void ThePageFollowsTheRevealUnlessTheBarOverlaysIt(double height, bool overlay, bool windowButtons, double inset)
    {
        var prefs = new Preferences { MenuBarOverPage = overlay, LightsInFullScreen = windowButtons };
        Assert.Equal(inset, prefs.FullScreenMenuBarInset(height));
    }
}
