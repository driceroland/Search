using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CloseTabsBelowTests
{
    private static (Browser Browser, Tab[] Tabs) Ready(int count, Preferences? prefs = null)
    {
        var tabs = Enumerable.Range(1, count).Select(i => new Tab { Url = "https://example.test/" + i, Name = "Tab " + i }).ToArray();
        var space = new Workspace { Tabs = [.. tabs], ActiveId = tabs[0].Id };
        var browser = new Browser(new WindowSession { Spaces = [space], SpaceId = space.Id }, prefs ?? new());
        browser.Restore();
        return (browser, tabs);
    }

    [Fact]
    public void ClosingRelativeToABackgroundTabRestoresOriginalFocusAndWholeBatch()
    {
        var (browser, tabs) = Ready(5);
        browser.Select(tabs[4]);
        Assert.Empty(browser.Closing(TabCloseAction.Below, tabs[4]));
        Assert.Empty(browser.Closing(TabCloseAction.Below, new Tab()));
        Assert.Equal(tabs[2..], browser.CloseTabs(TabCloseAction.Below, tabs[1]));
        Assert.Equal(tabs[..2], browser.Space.Tabs);
        Assert.Same(tabs[1], browser.Active);
        Assert.Equal("3 Closed Tabs", Assert.Single(browser.RecentlyClosed).Title);
        browser.Reopen();
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Same(tabs[4], browser.Active);
        Assert.Empty(browser.RecentlyClosed);
    }

    [Fact]
    public void AboveAndBelowKeepBothHalvesOfASplitAndAllPins()
    {
        var (browser, tabs) = Ready(7);
        tabs[0].SetPin(true);
        tabs[6].SetPin(true);
        browser.Split(tabs[2], tabs[4]);
        foreach (var member in new[] { tabs[2], tabs[4] })
        {
            Assert.Equal([tabs[1]], browser.Closing(TabCloseAction.Above, member));
            Assert.Equal([tabs[5]], browser.Closing(TabCloseAction.Below, member));
        }
        browser.CloseTabs(TabCloseAction.Above, tabs[4]);
        Assert.Equal([tabs[0], tabs[2], tabs[3], tabs[4], tabs[5], tabs[6]], browser.Space.Tabs);
        browser.Reopen();
        Assert.Equal(tabs, browser.Space.Tabs);
    }

    [Fact]
    public void MultipleGroupsAndSplitsAreRestoredByIdEvenWhenAnotherActionIsNewer()
    {
        var (browser, tabs) = Ready(9);
        var full = new TabGroup { Name = "Work", Collapsed = true };
        var half = new TabGroup { Name = "Messages" };
        browser.Space.Groups.AddRange([full, half]);
        tabs[6].GroupId = tabs[7].GroupId = full.Id;
        tabs[3].GroupId = tabs[4].GroupId = half.Id;
        browser.Split(tabs[4], tabs[5]);
        browser.Split(tabs[6], tabs[7]);
        browser.Select(tabs[1]);
        full.Collapsed = true;
        browser.CloseTabs(TabCloseAction.Below, tabs[3]);
        Assert.Equal([half], browser.Space.Groups);
        var id = Assert.Single(browser.RecentlyClosed).Id;
        browser.CloseOne(tabs[2]);
        Assert.NotNull(browser.Reopen(id));
        Assert.Equal([full, half], browser.Space.Groups);
        Assert.True(full.Collapsed);
        Assert.Equal(2, browser.Space.Splits.Count);
        Assert.Contains(browser.Space.Splits, pair => pair.SequenceEqual(new[] { tabs[4].Id, tabs[5].Id }));
        Assert.Contains(browser.Space.Splits, pair => pair.SequenceEqual(new[] { tabs[6].Id, tabs[7].Id }));
        Assert.Same(tabs[1], browser.Active);
        Assert.Same(tabs[2], browser.Reopen());
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Null(browser.Reopen(id));
    }

    [Fact]
    public void LargeBatchCountsOnceAndAnAbortedDocumentReviewChangesNothing()
    {
        var (browser, tabs) = Ready(200);
        Assert.Empty(browser.CloseTabs(TabCloseAction.Below, tabs[0], tab => tab != tabs[145]));
        Assert.Empty(browser.RecentlyClosed);
        Assert.Equal(tabs, browser.Space.Tabs);
        browser.CloseTabs(TabCloseAction.Below, tabs[0]);
        Assert.Equal(199, Assert.Single(browser.RecentlyClosed).Count);
        browser.Reopen();
        Assert.Equal(tabs, browser.Space.Tabs);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void ClearKeepsPickedTabsAndTheFrontSplitOnlyWhenAsked(bool keep)
    {
        var (browser, tabs) = Ready(6, new Preferences { ClearKeepsFront = keep });
        browser.Split(tabs[1], tabs[2]);
        browser.ExtendSelection(tabs[4], true);
        browser.CloseTabs(TabCloseAction.Clear);
        if (keep)
        {
            Assert.Equal(tabs[1..5], browser.Space.Tabs);
            Assert.Equal("2 Cleared Tabs", Assert.Single(browser.RecentlyClosed).Title);
            browser.CloseTabs(TabCloseAction.Clear);
        }
        Assert.Equal(Address.Blank, Assert.Single(browser.Space.Tabs).Url);
        browser.Reopen();
        if (keep) browser.Reopen();
        Assert.Equal(tabs, browser.Space.Tabs);
        Assert.Same(tabs[2], browser.Active);
        Assert.Equal([tabs[1].Id, tabs[2].Id], browser.Space.Panes);
    }

    [Fact]
    public void ClearNeverRemovesPinsOrNamedGroupsAndOthersKeepsPickedSplits()
    {
        var (browser, tabs) = Ready(8);
        tabs[0].SetPin(true);
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        tabs[1].GroupId = group.Id;
        browser.Split(tabs[2], tabs[3]);
        browser.ExtendSelection(tabs[5], false);
        Assert.Equal([tabs[1], tabs[4], tabs[6], tabs[7]], browser.Closing(TabCloseAction.Others, tabs[3]));
        browser.CloseTabs(TabCloseAction.Clear);
        Assert.Equal(tabs[..2], browser.Space.Tabs.Where(tab => tab.Url != Address.Blank));
        Assert.Equal(Address.Blank, browser.Active!.Url);
        browser.CloseTabs(TabCloseAction.Group, tabs[1]);
        Assert.Equal("Closed Group", browser.RecentlyClosed[0].Title);
        browser.Reopen();
        Assert.Equal(group, Assert.Single(browser.Space.Groups));
    }
}
