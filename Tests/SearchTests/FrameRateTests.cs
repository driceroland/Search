using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FrameRateTests
{
    [Fact]
    public void FreshProfilesUseTheReleaseDefaultAndRetainTheChosenMode()
    {
        var prefs = Preferences.FreshInstall();
        Assert.Equal(FastPages.Never, prefs.FastPages);
        prefs.FastPages = FastPages.Always;
        var saved = System.Text.Json.JsonSerializer.Serialize(prefs);
        Assert.Equal(FastPages.Always, System.Text.Json.JsonSerializer.Deserialize<Preferences>(saved)!.FastPages);
    }

    [Theory]
    [InlineData(60, 1)]
    [InlineData(100, 1)]
    [InlineData(119, 2)]
    [InlineData(120, 2)]
    [InlineData(144, 2)]
    [InlineData(240, 4)]
    [InlineData(null, 1)]
    public void HighRefreshFollowsPowerAndDisplay(int? display, int reduced)
    {
        var ac = new PageFrameRateStatus(display, PagePowerSource.PluggedIn, false);
        var battery = ac with { PowerSource = PagePowerSource.Battery };
        Assert.Equal(1, FrameRate.Divider(FastPages.Always, battery));
        Assert.Equal(1, FrameRate.Divider(FastPages.OnPower, ac));
        Assert.Equal(reduced, FrameRate.Divider(FastPages.OnPower, battery));
        Assert.Equal(reduced, FrameRate.Divider(FastPages.Never, ac));
    }

    [Theory]
    [InlineData(60)]
    [InlineData(120)]
    [InlineData(240)]
    public void ReportsDisplayModeAndLeavesPageCadenceToTheRuntime(int refreshHz)
    {
        var line = FrameRate.Describe(new(refreshHz, PagePowerSource.PluggedIn, false));
        Assert.Equal($"WebView2 and Windows manage page refresh. Windows reports {refreshHz} Hz for this display. Plugged in.", line);
    }

    [Fact]
    public void ReportsBatteryAndWindowsPowerSavingIndependently()
    {
        Assert.EndsWith(" On battery. Power saving is on.", FrameRate.Describe(new(120, PagePowerSource.Battery, true)));
        Assert.EndsWith(" Plugged in. Power saving is on.", FrameRate.Describe(new(120, PagePowerSource.PluggedIn, true)));
        Assert.EndsWith(" On battery.", FrameRate.Describe(new(120, PagePowerSource.Battery, false)));
    }

    [Theory]
    [InlineData(null)]
    [InlineData(0)]
    [InlineData(1)]
    public void HandlesUnavailableDisplayAndPowerReadings(int? refreshHz)
    {
        Assert.Equal("WebView2 and Windows manage page refresh. The display refresh rate is unavailable.",
            FrameRate.Describe(new(refreshHz, PagePowerSource.Unknown, null)));
    }
}
