using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SplitUndoTests
{
    private static Browser Open(out Tab[] tabs)
    {
        tabs = Enumerable.Range(1, 5).Select(i => new Tab { Url = $"https://example.test/{i}" }).ToArray();
        var space = new Workspace { Tabs = [.. tabs], ActiveId = tabs[0].Id };
        var browser = new Browser(new WindowSession { SpaceId = space.Id, Spaces = [space] }, new Preferences());
        browser.Restore();
        return browser;
    }

    [Fact]
    public void UndoPairReturnsBothTabsToTheirPlacesAndRestoresFocus()
    {
        var browser = Open(out var tabs);
        Assert.True(browser.PairTabs(tabs[0], tabs[3]));
        Assert.Equal([tabs[0].Id, tabs[3].Id], browser.Space.Panes);
        Assert.Same(tabs[3], browser.Active);

        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Empty(browser.Space.Splits);
        Assert.Same(tabs[0], browser.Active);
        Assert.Null(browser.UndoSplitEdit());
    }

    [Fact]
    public void UndoAddingAnExistingPageRestoresThePairAndItsWidths()
    {
        var browser = Open(out var tabs);
        Assert.True(browser.PairTabs(tabs[0], tabs[2]));
        Assert.True(browser.ResizeSplit([.68, .32]));
        var before = browser.Space.Tabs.ToArray();

        Assert.True(browser.PairTabs(tabs[0], tabs[4], beside: true));
        Assert.Equal([tabs[0].Id, tabs[4].Id, tabs[2].Id], browser.Space.Panes);
        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal([tabs[0].Id, tabs[2].Id], browser.Space.Panes);
        Assert.Equal(before, browser.Space.Tabs);
        Assert.Equal(.68, browser.Space.PaneShare(tabs[0].Id), 6);
        Assert.Same(tabs[2], browser.Active);
        Assert.False(browser.CanUndoSplitSize);
    }

    [Fact]
    public void UndoNewBlankPaneRemovesOnlyTheBlankAndLeavesTheOriginalPrivatePair()
    {
        var browser = Open(out var tabs);
        tabs[0].Private = tabs[2].Private = true;
        Assert.True(browser.PairTabs(tabs[0], tabs[2]));
        browser.Select(tabs[0]);
        var before = browser.Space.Tabs.ToArray();

        Assert.True(browser.SplitWithNewTab(tabs[0]));
        var blank = Assert.IsType<Tab>(browser.Active);
        Assert.Equal(Address.Blank, blank.Url);
        Assert.True(blank.Private);
        Assert.Equal([tabs[0].Id, blank.Id, tabs[2].Id], browser.Space.Panes);

        Assert.Same(blank, Assert.Single(browser.UndoSplitEdit()!));
        Assert.Equal([tabs[0].Id, tabs[2].Id], browser.Space.Panes);
        Assert.Equal(before, browser.Space.Tabs);
        Assert.Same(tabs[0], browser.Active);
    }

    [Fact]
    public void UndoPickedTabsRestoresTheOriginalPinAndTheLivePage()
    {
        var browser = Open(out var tabs);
        var pin = tabs[0];
        pin.Name = "Original pin";
        pin.SetPin(true, row: true);
        pin.PinLetter = "P";
        var home = pin.Url;
        pin.Url += "/away";
        var liveUrl = pin.Url;
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        tabs[3].GroupId = group.Id;
        browser.ExtendSelection(tabs[2], false);
        browser.ExtendSelection(tabs[3], false);

        Assert.True(browser.SplitSelection());
        var replacement = Assert.Single(browser.Space.Tabs, tab => tab.IsPin);
        Assert.Equal(home, replacement.Url);
        Assert.Contains(pin.Id, browser.Space.Panes);
        Assert.False(pin.IsPin);
        Assert.Empty(browser.Space.Groups);

        Assert.Same(replacement, Assert.Single(browser.UndoSplitEdit()!));
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Empty(browser.Space.Splits);
        Assert.Same(group, Assert.Single(browser.Space.Groups));
        Assert.Equal(group.Id, tabs[3].GroupId);
        Assert.Same(pin, browser.Active);
        Assert.True(pin.PinnedAsRow);
        Assert.Equal(home, pin.PinHome);
        Assert.Equal("P", pin.PinLetter);
        Assert.Equal("Original pin", pin.Name);
        Assert.Equal(liveUrl, pin.Url);
    }

    [Fact]
    public void UndoStartingFromAPinRestoresTheOriginalPinAndDropsTheGeneratedTabs()
    {
        var browser = Open(out var tabs);
        var pin = tabs[0];
        pin.SharedPinUrl = pin.Url;
        pin.Url += "/live";
        var home = pin.SharedPinUrl;
        Assert.True(browser.SplitWithNewTab(pin));
        Assert.False(pin.IsPin);
        Assert.Equal(2, browser.Space.Panes.Count);
        Assert.Equal(2, browser.UndoSplitEdit()!.Length);
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Same(pin, browser.Active);
        Assert.Equal(home, pin.SharedPinUrl);
        Assert.EndsWith("/live", pin.Url);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void UndoRemovalRestoresMembershipOrderWidthsAndFocus(bool wholeSplit)
    {
        var browser = Open(out var tabs);
        Assert.True(browser.PairTabs(tabs[0], tabs[1]));
        Assert.True(browser.PairTabs(tabs[0], tabs[2]));
        Assert.True(browser.ResizeSplit([.29, .45, .26]));
        var panes = browser.Space.Panes.ToArray();
        var before = browser.Space.Tabs.ToArray();

        Assert.True(wholeSplit ? browser.SeparateSplit(tabs[2]) : browser.LeaveSplit(tabs[1]));
        Assert.Equal(wholeSplit ? 1 : 2, browser.Space.Panes.Count);
        Assert.Equal(before, browser.Space.Tabs);
        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(panes, browser.Space.Panes);
        Assert.Equal(.45, browser.Space.PaneShare(tabs[1].Id), 6);
        Assert.Same(tabs[2], browser.Active);
        Assert.False(browser.CanUndoSplitSize);
    }

    [Fact]
    public void UndoDropRestoresBothOriginalSplits()
    {
        var browser = Open(out var tabs);
        Assert.True(browser.PairTabs(tabs[0], tabs[1]));
        Assert.True(browser.PairTabs(tabs[2], tabs[3]));
        var before = browser.Space.Tabs.ToArray();
        Assert.True(browser.DropOnTab(tabs[0], tabs[3], SplitSide.Left));
        Assert.Equal([tabs[2].Id, tabs[0].Id, tabs[3].Id], browser.Space.Panes);
        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(before, browser.Space.Tabs);
        Assert.Equal([tabs[0].Id, tabs[1].Id], browser.Space.Splits[0]);
        Assert.Equal([tabs[2].Id, tabs[3].Id], browser.Space.Panes);
        Assert.Same(tabs[3], browser.Active);
    }

    [Fact]
    public void ClosingAndReopeningAPageCannotReenableAnOlderSplitUndo()
    {
        var browser = Open(out var tabs);
        Assert.True(browser.PairTabs(tabs[0], tabs[2]));
        Assert.True(browser.LeaveSplit(tabs[2]));
        Assert.True(browser.CanUndoSplitEdit);
        browser.CloseOne(tabs[2]);
        Assert.False(browser.CanUndoSplitEdit);
        Assert.DoesNotContain(tabs[2], browser.Space.Tabs);

        Assert.Same(tabs[2], browser.Reopen());
        Assert.Empty(browser.Space.Splits);
        Assert.Null(browser.UndoSplitEdit());
    }

    [Fact]
    public void ANewPaneWithADraftStaysOpen()
    {
        var browser = Open(out var tabs);
        Assert.True(browser.SplitWithNewTab(tabs[0]));
        var blank = Assert.IsType<Tab>(browser.Active);
        blank.Draft = "A thought worth keeping";
        Assert.Null(browser.UndoSplitEdit());
        Assert.Contains(blank, browser.Space.Tabs);
        Assert.Equal([tabs[0].Id, blank.Id], browser.Space.Panes);
    }

    [Fact]
    public void ResizeSupersedesAnEarlierStructuralUndo()
    {
        var browser = Open(out var tabs);
        Assert.True(browser.PairTabs(tabs[0], tabs[2]));
        Assert.True(browser.ResizeSplit([.6, .4]));
        Assert.Null(browser.UndoSplitEdit());
        Assert.True(browser.UndoSplitSize());
        Assert.Null(browser.UndoSplitEdit());
        Assert.Equal([tabs[0].Id, tabs[2].Id], browser.Space.Panes);
    }
}
