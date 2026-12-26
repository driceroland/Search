using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class NewTabAfterCurrentTests
{
    [Theory]
    [InlineData(NewTabPlacement.BesideCurrent, false, 4)]
    [InlineData(NewTabPlacement.BesideCurrent, true, 2)]
    [InlineData(NewTabPlacement.End, true, 4)]
    [InlineData(NewTabPlacement.Top, false, 0)]
    public void TheKeyboardPlacementIsIndependent(NewTabPlacement placement, bool after, int index)
    {
        var (browser, prefs, tabs) = Example();
        Assert.False(prefs.NewTabAfterCurrent);
        prefs.NewTabPosition = placement;
        prefs.NewTabAfterCurrent = after;
        browser.Select(tabs[1]);
        var opened = browser.LaunchTab();
        Assert.Same(opened, browser.Space.Tabs[index]);
    }

    [Fact]
    public void BlankMovesBesideCurrentAndDoesNotMoveOnRepeat()
    {
        var (browser, prefs, tabs) = Example();
        var blank = browser.LaunchTab();
        prefs.NewTabAfterCurrent = true;
        browser.Select(tabs[1]);
        Assert.Same(blank, browser.LaunchTab());
        Assert.Same(blank, browser.LaunchTab());
        Assert.Same(blank, browser.Space.Tabs[2]);
        Assert.Single(browser.Space.Tabs, tab => tab.Url == Address.Blank);
        browser.Select(tabs[1]);
        Assert.Same(browser.LaunchTab(isPrivate: true), browser.Space.Tabs[2]);
        Assert.True(browser.Active!.Private);
    }

    [Fact]
    public void ANewTabStaysOutsidePinsGroupsAndSplits()
    {
        var (browser, prefs, tabs) = Example();
        prefs.NewTabAfterCurrent = true;
        tabs[0].SetPin(true);
        tabs[1].SetPin(true);
        browser.Select(tabs[0]);
        Assert.Same(browser.LaunchTab(), browser.Space.Tabs[2]);
        Assert.True(browser.Split(tabs[2], tabs[3]));
        browser.Select(tabs[2]);
        var blank = browser.LaunchTab();
        Assert.Same(blank, browser.Space.Tabs[^1]);
        Assert.Single(browser.Space.Splits);
        Assert.Single(browser.Space.Panes);
        tabs[2].GroupId = tabs[3].GroupId = Guid.NewGuid();
        browser.Select(tabs[2]);
        Assert.Null(browser.LaunchTab().GroupId);
        Assert.Same(blank, browser.Space.Tabs[^1]);
    }

    private static (Browser, Preferences, Tab[]) Example()
    {
        var prefs = new Preferences();
        var tabs = Enumerable.Range(0, 4).Select(n => new Tab { Url = "https://example.org/" + n }).ToArray();
        var browser = new Browser(new WindowSession { Spaces = [new Workspace { Tabs = tabs.ToList() }] }, prefs);
        browser.Restore();
        return (browser, prefs, tabs);
    }
}
