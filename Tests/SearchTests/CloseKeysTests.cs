using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CloseKeysTests
{
    [Fact]
    public void OnlyOneLoosePageCanCloseItsWindowAndBothPreferencesExcludeEachOther()
    {
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var only = browser.Active!;
        only.Url = "https://example.test/";
        Assert.False(browser.ClosesWindowWithPage(only));
        prefs.CloseWindowWithPage = true;
        Assert.False(prefs.KeepWindowOpen);
        Assert.True(browser.ClosesWindowWithPage(only));
        prefs.KeepWindowOpen = true;
        Assert.False(prefs.CloseWindowWithPage);
        prefs.CloseWindowWithPage = true;
        var pin = browser.Open("https://pin.test/");
        pin.SetPin(true);
        Assert.False(browser.ClosesWindowWithPage(only));
        browser.NewSpace("Space", false);
        prefs.UsesSpaces = true;
        Assert.True(browser.KeepsEmptyTab);
        prefs.UsesSpaces = false;
        Assert.False(browser.KeepsEmptyTab);
    }

    [Fact]
    public void GroupedPageCanBePutAwayOncePerAddressWithoutBeingClosed()
    {
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var first = browser.Active!;
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        var tab = browser.Open("https://example.test/a");
        tab.GroupId = group.Id;
        Assert.True(browser.ShouldPutAway(tab));
        browser.PutAwayGrouped(tab);
        Assert.True(tab.PutDown && tab.Waiting);
        Assert.Same(first, browser.Active);
        Assert.Contains(tab, browser.Space.Tabs);
        Assert.Empty(browser.RecentlyClosed);
        browser.Select(tab);
        Assert.False(browser.ShouldPutAway(tab));
        tab.Url = "https://example.test/b";
        Assert.True(browser.ShouldPutAway(tab));
        prefs.CloseGroupedTabs = true;
        Assert.False(browser.ShouldPutAway(tab));
        Assert.True(browser.ShouldPutAway(tab, force: true));
        tab.SetPin(true, row: true, group: group.Id);
        Assert.False(browser.ShouldPutAway(tab, force: true));
    }

    [Fact]
    public void PickedGroupClosesAsOneActionWhenEnabled()
    {
        var browser = new Browser(new WindowSession(), new() { CloseGroupedTabs = true });
        browser.Restore();
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        var one = browser.Open("https://one.test/");
        var two = browser.Open("https://two.test/");
        one.GroupId = two.GroupId = group.Id;
        browser.ExtendSelection(one, false);
        browser.CloseTabs(TabCloseAction.Selected);
        Assert.Single(browser.Space.Tabs);
        Assert.Equal(2, Assert.Single(browser.RecentlyClosed).Count);
        browser.Reopen();
        Assert.Equal([one, two], browser.Space.Tabs.Where(tab => tab.GroupId == group.Id));
    }
}
