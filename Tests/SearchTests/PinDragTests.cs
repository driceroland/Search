using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinDragTests
{
    [Fact]
    public void ColumnZonesIncludeTheBandForTheFirstSquare()
    {
        Assert.Equal(DropZone.Squares, PinDrop.Zone(50, 37, 212, 34, null));
        Assert.Equal(DropZone.Loose, PinDrop.Zone(50, 39, 212, 34, null));
        Assert.Equal(DropZone.Squares, PinDrop.Zone(50, -1, 212, null, null));
        Assert.Equal(DropZone.Loose, PinDrop.Zone(50, 5, 212, null, null));
        Assert.Equal(DropZone.Listed, PinDrop.Zone(50, 60, 212, 34, new(0, 44, 212, 58)));
        Assert.Equal(DropZone.None, PinDrop.Zone(400, 10, 212, 34, null));
    }

    [Fact]
    public void RowsFollowTheGapLeftForTheDraggedTab()
    {
        double[] heights = [28, 28, 28];
        Assert.Equal(0, PinDrop.RowSlot(5, heights, 2));
        Assert.Equal(1, PinDrop.RowSlot(20, heights, 2));
        Assert.Equal(3, PinDrop.RowSlot(200, heights, 2));
        foreach (var y in new[] { 31, 57, 70 }) Assert.Equal(1, PinDrop.RowSlot(y, heights, 2, (1, 28)));
        Assert.Equal(2, PinDrop.RowSlot(80, heights, 2, (1, 28)));
    }

    [Fact]
    public void LooseInsertionAndSlotAreInverses()
    {
        Assert.Equal(3, PinDrop.LooseInsertion(2, 1));
        Assert.Equal(5, PinDrop.LooseInsertion(4, 1));
        for (var carrying = 0; carrying < 5; carrying++)
            for (var slot = 0; slot < 5; slot++)
                Assert.Equal(slot, PinDrop.LooseSlot(PinDrop.LooseInsertion(slot, carrying), carrying));
    }

    [Fact]
    public void GridSlotsKeepSharedPinsAhead()
    {
        var cells = PinDrop.Cells(3, 206, new());
        Assert.Equal(0, PinDrop.GridSlot(10, 17, cells));
        Assert.Equal(1, PinDrop.GridSlot(100, 17, cells));
        Assert.Equal(2, PinDrop.GridSlot(300, 60, cells));
        Assert.Equal(1, PinDrop.LocalSlot(0, 3, 1));
        Assert.Equal(2, PinDrop.LocalSlot(9, 3, 1));
        Assert.Equal(0, PinDrop.LocalSlot(0, 3, 0));
    }

    [Fact]
    public void DroppingAcrossSectionsKeepsThePageAndItsPosition()
    {
        var (browser, t) = Example();
        t[0].SetPin(true);
        t[1].SetPin(true);
        Assert.True(browser.DropTab(t[3], DropZone.Squares, 1));
        Assert.Equal([t[0], t[3], t[1], t[2], t[4]], browser.Space.Tabs);
        Assert.True(browser.DropTab(t[0], DropZone.Loose, 1));
        Assert.Equal([t[3], t[1], t[2], t[0], t[4]], browser.Space.Tabs);
        Assert.Null(t[0].PinHome);
        var folder = Guid.NewGuid();
        Assert.True(browser.DropTab(t[0], DropZone.Listed, 0, folder));
        Assert.True(t[0].PinnedAsRow);
        Assert.Equal(folder, t[0].GroupId);
        Assert.True(browser.DropTab(t[0], DropZone.Squares, 0));
        Assert.Null(t[0].GroupId);
        Assert.False(t[0].PinnedAsRow);
    }

    [Fact]
    public void DroppingEitherPaneCarriesThePairInDisplayOrder()
    {
        var (browser, t) = Example();
        Assert.True(browser.Split(t[1], t[2]));
        Assert.True(browser.DropTab(t[2], DropZone.Squares, 0));
        Assert.Equal([t[1], t[2]], browser.PinUnit(t[1]));
        Assert.Equal([t[1], t[2]], browser.Space.Tabs.Take(2));
        Assert.Equal([t[1], t[0], t[3], t[4]], browser.TabKeyOrder());
        Assert.Same(t[0], browser.StepTab(1));
        Assert.True(browser.DropTab(t[1], DropZone.Loose, 1));
        Assert.Equal(t, browser.Space.Tabs);
        Assert.Equal([t[1].Id, t[2].Id], browser.Space.Panes);
        Assert.All(t, tab => Assert.False(tab.IsPin));
    }

    [Fact]
    public void PrivateInternalAndSharedTabsCannotBecomeLocalPins()
    {
        var (browser, t) = Example();
        t[0].Private = true;
        t[1].Url = Address.Settings;
        t[2].SharedPinUrl = t[2].Url;
        foreach (var tab in t.Take(3)) Assert.False(browser.DropTab(tab, DropZone.Listed, 1));
        Assert.Equal(t, browser.Space.Tabs);
    }

    private static (Browser, Tab[]) Example()
    {
        var browser = new Browser(new WindowSession(), new() { ListPins = true });
        browser.Restore();
        browser.Active!.Url = "https://example.org/0";
        for (var i = 1; i < 5; i++) browser.Open($"https://example.org/{i}");
        return (browser, browser.Space.Tabs.ToArray());
    }
}
