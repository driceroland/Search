using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FrameRateTests
{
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
