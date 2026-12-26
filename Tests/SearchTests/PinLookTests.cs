using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinLookTests
{
    [Fact]
    public void DefaultAndAlternateCornersUseTheOriginalRatios()
    {
        var prefs = new Preferences();
        Assert.Equal(PinCorner.Rounded, prefs.PinCorner);
        Assert.Equal(PinSize.Compact, prefs.PinSize);
        Assert.Equal([2d, 5, 9, 13], Enum.GetValues<PinCorner>().Select(corner => PinDrop.Radius(corner, 34)));
    }

    [Fact]
    public void LargeFitsFewerPerRow()
    {
        var compact = PinDrop.Cells(8, 176, new());
        var large = PinDrop.Cells(8, 176, new() { PinSize = PinSize.Large });
        Assert.Equal(8, compact.Length);
        Assert.Equal(8, large.Length);
        Assert.True(large.Min(cell => cell.Width) > compact.Min(cell => cell.Width));
        Assert.True(large.Count(cell => cell.Y == 0) < compact.Count(cell => cell.Y == 0));
    }

    [Fact]
    public void RoomierAndArcSquaresUseTheReleaseDimensions()
    {
        var prefs = new Preferences { RoomyTabs = true };
        Assert.Equal(44, PinDrop.Cells(3, 210, prefs)[0].Height);
        prefs.RoomySquares = false;
        Assert.Equal(34, PinDrop.Cells(3, 210, prefs)[0].Height);
        prefs.ArcSidebar = true;
        Assert.Equal(48, PinDrop.Cells(3, 210, prefs)[0].Height);
        prefs.RoomyTabs = false;
        Assert.Equal(46, PinDrop.Cells(3, 210, prefs)[0].Height);
    }
}
