using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SplitKeyTests
{
    private static (Browser Browser, Tab[] Tabs) Ready()
    {
        var tabs = Enumerable.Range(1, 6).Select(i => new Tab { Url = $"https://example.test/{i}" }).ToArray();
        var space = new Workspace { Tabs = [.. tabs], ActiveId = tabs[0].Id };
        var browser = new Browser(new WindowSession { Spaces = [space], SpaceId = space.Id }, new Preferences());
        browser.Restore();
        return (browser, tabs);
    }

    [Fact]
    public void TwoPickedTabsStillPairBesideAnotherPair()
    {
        var (browser, tabs) = Ready();
        Assert.True(browser.Split(tabs[0], tabs[1]));
        browser.Select(tabs[2]);
        browser.ExtendSelection(tabs[3], false);
        Assert.Equal(2, browser.SplitSelectionCount(tabs[2]));
        Assert.True(browser.SplitSelection());
        Assert.Equal(2, browser.Space.Splits.Count);
        Assert.Equal(new[] { tabs[2].Id, tabs[3].Id }, browser.Space.Panes);
        Assert.Empty(browser.Selection);
        browser.Select(tabs[2]);
        browser.Separate();
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Same(tabs[2], browser.Active);
        Assert.Equal(new[] { tabs[0].Id, tabs[1].Id }, Assert.Single(browser.Space.Splits));
    }

    [Fact]
    public void RangeStartsAtTheLastClickAndAdditiveSelectionStaysInColumnOrder()
    {
        var (browser, tabs) = Ready();
        browser.ExtendSelection(tabs[4], false);
        browser.ExtendSelection(tabs[3], true);
        Assert.True(browser.Selection.SetEquals([tabs[3].Id, tabs[4].Id]));
        browser.ExtendSelection(tabs[1], true, additive: true);
        Assert.True(browser.SplitSelection(tabs[2]));
        Assert.Equal(tabs[1..5].Select(t => t.Id), browser.Space.Panes);
        Assert.Same(tabs[2], browser.Active);
        Assert.Empty(browser.Selection);
    }

    [Fact]
    public void SelectionDetachesOnlyTheChosenPagesAndRejectsAnExistingPair()
    {
        var (browser, tabs) = Ready();
        browser.Split(tabs[0], tabs[1]);
        browser.Split(tabs[0], tabs[2]);
        browser.ExtendSelection(tabs[0], false);
        Assert.False(browser.SplitSelection());
        browser.Select(tabs[1]);
        browser.ExtendSelection(tabs[5], false);
        Assert.True(browser.SplitSelection(tabs[1]));
        Assert.Equal(new[] { tabs[1].Id, tabs[5].Id }, browser.Space.Panes);
        Assert.Contains(browser.Space.Splits, s => s.SequenceEqual([tabs[0].Id, tabs[2].Id]));
    }

    [Fact]
    public void MixedSelectionKeepsAPinAtHomeAndUsesTheLivePageInTheSplit()
    {
        var (browser, tabs) = Ready();
        var pin = tabs[0];
        var home = pin.Url;
        pin.SetPin(true);
        pin.Url += "/away";
        browser.ExtendSelection(tabs[2], false);
        Assert.True(browser.SplitSelection(pin));
        Assert.Same(pin, browser.Active);
        Assert.False(pin.IsPin);
        Assert.Equal(new[] { pin.Id, tabs[2].Id }, browser.Space.Panes);
        Assert.Equal(home, Assert.Single(browser.Space.Tabs, tab => tab.IsPin).Url);
    }

    [Fact]
    public void InvalidSelectionsDoNotChangeTheWindow()
    {
        var (browser, tabs) = Ready();
        browser.ExtendSelection(tabs[5], true);
        Assert.False(browser.SplitSelection());
        browser.Select(tabs[0]);
        tabs[1].Private = true;
        browser.ExtendSelection(tabs[1], false);
        Assert.Empty(browser.Selection);
        tabs[2].Url = Address.Settings;
        browser.ExtendSelection(tabs[2], false);
        Assert.False(browser.SplitSelection());
        Assert.Empty(browser.Space.Splits);
        Assert.Equal(tabs, browser.Space.Tabs);
    }
}
