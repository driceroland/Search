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
