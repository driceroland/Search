using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HiddenPanelTests
{
    [Fact]
    public void OpensAwayFromWhereTheHiddenThingsSat()
    {
        static Veil Item(string? note) => new("#card", "Card", note);
        Assert.False(HiddenPanelSpot.Open([]).Leading);
        Assert.False(HiddenPanelSpot.Open([Item("10×10 · top left"), Item(null)]).Leading);
        Assert.True(HiddenPanelSpot.Open([Item("10×10 · top right")]).Leading);
        Assert.True(HiddenPanelSpot.Open([Item("1×1 · middle right"), Item("1×1 · bottom right"), Item("1×1 · top left")]).Leading);
        Assert.False(HiddenPanelSpot.Open([Item("1×1 · top centre")]).Leading);
    }

    [Fact]
    public void DraggedStaysInTheWindow()
    {
        var right = new HiddenPanelSpot(false);
        Assert.Equal(new HiddenPanelSpot(false, -200, 100), right.Kept(-200, 100, 1000, 700));
        Assert.Equal(0, right.Kept(500, 0, 1000, 700).X);
        Assert.Equal(-(1000 - 380 - 28), right.Kept(-5000, 0, 1000, 700).X);
        var left = new HiddenPanelSpot(true, 50, 0);
        Assert.Equal(0, left.Kept(-500, 0, 1000, 700).X);
        Assert.Equal(580, left.Kept(0, 5000, 1000, 700).Y);
        Assert.Equal(-36, left.Kept(0, -5000, 1000, 700, 36).Y);
        Assert.Equal(new HiddenPanelSpot(true), left.Kept(100, 100, 200, 80));
    }
}
