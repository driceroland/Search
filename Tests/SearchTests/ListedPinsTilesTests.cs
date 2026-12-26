using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ListedPinsTilesTests
{
    [Fact]
    public void OnlyAvailableWithPinnedRowsDownTheSide()
    {
        var prefs = new Preferences();
        Assert.False(prefs.ListedPinTiles);
        prefs.ListedPinTiles = true;
        Assert.False(prefs.ShowsListedPinTiles);
        prefs.ListPins = true;
        Assert.True(prefs.ShowsListedPinTiles);
        prefs.Layout = TabLayout.AcrossTop;
        Assert.False(prefs.ShowsListedPinTiles);
    }

    [Fact]
    public void TheLastRowIsLeftAlignedWithTheSameWidth()
    {
        var cells = PinDrop.Cells(5, 200, new(), listed: true);
        Assert.Equal(5, cells.Length);
        Assert.Single(cells.Select(cell => cell.Width).Distinct());
        Assert.Equal(27, cells[0].Height);
        Assert.Equal(0, cells[3].X);
        Assert.True(PinDrop.Cells(2, 200, new())[0].Width > cells[0].Width);
    }

    [Fact]
    public void GridSlotPicksTheNearestTile()
    {
        var cells = PinDrop.Cells(4, 200, new(), listed: true);
        foreach (var (cell, index) in cells.Select((cell, index) => (cell, index)))
            Assert.Equal(index, PinDrop.GridSlot(cell.X + cell.Width / 2, cell.Y + cell.Height / 2, cells));
    }
}
