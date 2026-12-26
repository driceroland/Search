using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class GroupCommandLinksTests
{
    [Fact]
    public void OnlyControlClicksCreateGroupsAndExistingNamesAreKept()
    {
        var prefs = new Preferences();
        var browser = new Browser(new(), prefs);
        browser.Restore();
        var source = browser.Active!;
        source.Url = "https://example.org/";
        var target = new Uri("https://example.net/");
        Assert.False(prefs.GroupControlLinks);
        var earlier = browser.OpenLink(source, target, true, false);
        prefs.GroupControlLinks = true;
        var middle = browser.OpenLink(source, target, false, false);
        Assert.Empty(browser.Space.Groups);
        var first = browser.OpenLink(source, target, true, false);
        var group = Assert.Single(browser.Space.Groups);
        Assert.Equal("example.org", group.Name);
        group.Name = "Reading";
        var second = browser.OpenLink(source, new Uri(target, "two"), true, false);
        Assert.Equal([source, first, second], browser.Space.Tabs.Where(tab => tab.GroupId == group.Id));
        Assert.Same(source, browser.Active);
        Assert.Equal("Reading", Assert.Single(browser.Space.Groups).Name);
        Assert.Null(middle.GroupId);
        Assert.Null(earlier.GroupId);
    }

    [Fact]
    public void FrontLinksRespectTheSeparatePlacementSwitchAndKeepSiblingsInOrder()
    {
        var prefs = new Preferences();
        var browser = new Browser(new(), prefs);
        browser.Restore();
        var source = browser.Active!;
        var tail = browser.Open("https://example.net/end", select: false);
        Assert.True(prefs.FrontLinksBeside);
        var first = browser.OpenLink(source, new("https://example.net/1"), false, true);
        var second = browser.OpenLink(source, new("https://example.net/2"), false, true);
        Assert.Equal([source, first, second, tail], browser.Space.Tabs);
        prefs.FrontLinksBeside = false;
        browser.Select(source);
        var last = browser.OpenLink(source, new("https://example.net/3"), false, true);
        Assert.Same(last, browser.Space.Tabs[^1]);
        var background = browser.OpenLink(source, new("https://example.net/4"), false, false);
        Assert.True(browser.Space.Tabs.IndexOf(background) < browser.Space.Tabs.IndexOf(tail));
        Assert.Same(last, browser.Active);
    }

    [Fact]
    public void ControlShiftBringsTheLinkForwardAndKeepsASplitTogether()
    {
        var browser = new Browser(new(), new() { GroupControlLinks = true });
        browser.Restore();
        var source = browser.Active!;
        var partner = browser.Open("https://example.org/");
        Assert.True(browser.Split(source, partner));
        var link = browser.OpenLink(partner, new("https://example.net/"), true, true);
        Assert.Equal([source, partner, link], browser.Space.Tabs.Where(tab => tab.GroupId == partner.GroupId));
        Assert.Same(link, browser.Active);
        Assert.Equal([source.Id, partner.Id], Assert.Single(browser.Space.Splits));
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void PinsAndPrivateTabsNeverStartGroups(bool isPrivate)
    {
        var browser = new Browser(new(), new() { GroupControlLinks = true });
        browser.Restore();
        var tab = browser.Open("https://example.org/", isPrivate);
        if (!isPrivate) tab.SetPin(true);
        var opened = browser.OpenLink(tab, new("https://example.net/"), true, false);
        Assert.Empty(browser.Space.Groups);
        Assert.Equal(isPrivate, opened.Private);
        Assert.False(opened.IsPin);
        Assert.Null(opened.GroupId);
    }
}
