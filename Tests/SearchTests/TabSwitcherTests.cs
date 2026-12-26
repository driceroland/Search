using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TabSwitcherTests
{
    [Fact]
    public void TenDistinctCardsRespectBackAndBehindPreference()
    {
        var switcher = new TabSwitcher();
        var ids = Enumerable.Range(0, 100).Select(_ => Guid.NewGuid()).ToArray();
        var previous = Guid.NewGuid();
        var row = new[] { ids[0], ids[0], previous }.Concat(ids);
        switcher.Left(previous);
        switcher.OpenedBehind(ids[99]);
        switcher.OpenedBehind(Guid.NewGuid());
        var rest = ids.Skip(1).Take(7);
        Assert.Equal(new[] { ids[0], previous, ids[99] }.Concat(rest), switcher.Ordered(row, ids[0], false));
        Assert.Equal(new[] { ids[0], ids[99], previous }.Concat(rest), switcher.Ordered(row, ids[0], true));
        Assert.Empty(switcher.Ordered([], null, true));
    }

    [Fact]
    public void ClosingDropsItsHistoryAndRevisitingChangesDirection()
    {
        var switcher = new TabSwitcher();
        var ids = Enumerable.Range(0, 4).Select(_ => Guid.NewGuid()).ToArray();
        foreach (var id in ids.Reverse()) switcher.Visit(id);
        switcher.OpenedBehind(ids[3]);
        Assert.Equal(new[] { ids[0], ids[1], ids[3], ids[2] }, switcher.Ordered(ids, ids[0], false));
        switcher.Forget(ids[3]);
        Assert.Equal(ids, switcher.Ordered(ids, ids[0], false));
    }

    [Theory]
    [InlineData(0, 6, -1, 5)]
    [InlineData(5, 6, 1, 0)]
    [InlineData(4, 6, 5, 5)]
    [InlineData(2, 4, 5, 2)]
    [InlineData(7, 9, -5, 2)]
    [InlineData(7, 9, 5, 7)]
    public void ArrowsWalkRowsAndColumns(int index, int count, int step, int expected) =>
        Assert.Equal(expected, TabSwitcher.Move(index, count, step));

    [Fact]
    public void OmitsPrivateTabsSleepingPinsHiddenPanesAndInactiveGroupedTabs()
    {
        var prefs = new Preferences();
        var group = new TabGroup();
        var tabs = Enumerable.Range(0, 8).Select(n => new Tab { Name = $"Tab {n}" }).ToList();
        var space = new Workspace { Tabs = tabs, ActiveId = tabs[0].Id, Groups = [group], Splits = [[tabs[0].Id, tabs[1].Id]] };
        tabs[2].Private = true;
        tabs[3].Pinned = tabs[4].Pinned = true;
        tabs[4].Waiting = false;
        tabs[5].GroupId = group.Id;
        tabs[6].PutDown = true;
        tabs[6].GroupId = group.Id;
        var browser = new Browser(new WindowSession { Spaces = [space], SpaceId = space.Id }, prefs);
        browser.VisitActiveRow();
        Assert.Equal(new[] { tabs[0], tabs[4], tabs[7] }, browser.SwitcherTabs());
        prefs.SwitcherLeavesOutPins = true;
        Assert.Equal(new[] { tabs[0], tabs[7] }, browser.SwitcherTabs());
        browser.Select(tabs[4]);
        Assert.Equal(tabs[4], browser.SwitcherTabs()[0]);
    }

    [Fact]
    public void DefaultWalksBackAndBehindFirstPrefersTheNewestBackgroundLink()
    {
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var previous = browser.Active;
        var current = browser.Open("https://example.test/1");
        browser.OpenLink(current, new("https://example.test/2"), controlClick: false, foreground: false);
        var behind = browser.OpenLink(current, new("https://example.test/3"), controlClick: false, foreground: false);
        Assert.Same(previous, browser.SwitcherTabs()[1]);
        prefs.SwitcherBehindFirst = true;
        Assert.Same(behind, browser.SwitcherTabs()[1]);
    }
}
