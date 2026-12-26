using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class WheelZoomTests
{
    [Fact]
    public void ControlAndANotchZoomOnlyWithTheSwitchOn()
    {
        var notch = new WheelZoom.Notch(true, false, false, false, 1);
        Assert.Null(WheelZoom.Factor(notch, on: false));
        Assert.Equal(1.1, WheelZoom.Factor(notch, on: true)!.Value, 0.0001);
        Assert.Equal(1 / 1.1, WheelZoom.Factor(notch with { DeltaY = -3 }, on: true)!.Value, 0.0001);
    }

    [Fact]
    public void OnlyAPlainWheelWithControlAloneChangesZoom()
    {
        var notch = new WheelZoom.Notch(true, false, false, false, 1);
        Assert.Null(WheelZoom.Factor(notch with { Command = false }, on: true));
        Assert.Null(WheelZoom.Factor(notch with { OtherModifiers = true }, on: true));
        Assert.Null(WheelZoom.Factor(notch with { Precise = true }, on: true));
        Assert.Null(WheelZoom.Factor(notch with { Phased = true }, on: true));
        Assert.Null(WheelZoom.Factor(notch with { DeltaY = 0 }, on: true));
    }
}
