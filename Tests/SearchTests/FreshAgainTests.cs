using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FreshAgainTests
{
    [Fact]
    public void LooseTabsGoPinsAndNamedStayAndReopenRestoresTheWholeBatch()
    {
        var browser = new Browser(new WindowSession(), new Preferences());
        browser.Restore();
        browser.Active!.Url = "https://loose.example/";
        var named = browser.Open("https://named.example/");
        named.Name = "Mine";
        var pin = browser.Open("https://pinned.example/");
        pin.SetPin(true, false);
        var last = browser.Open("https://front.example/");
        browser.StartFreshAgain();
        Assert.Equal([named, pin], browser.Space.Tabs.Where(tab => tab.Url != Address.Blank));
        Assert.Equal(Address.Blank, browser.Active?.Url);
        Assert.Single(browser.Space.Tabs, tab => tab.Url == Address.Blank);
        Assert.Single(browser.RecentlyClosed);
        Assert.NotNull(browser.Reopen());
        Assert.Same(last, browser.Active);
        Assert.Contains(browser.Space.Tabs, tab => tab.Url == "https://loose.example/");
    }

    [Fact]
    public void ReopeningIsOneShotAndPreservesTheOtherSpaces()
    {
        var active = new Workspace { Tabs = [new Tab { Url = "https://loose.example/" }] };
        var other = new Workspace { Tabs = [new Tab { Url = "https://other.example/" }] };
        var session = new WindowSession { Spaces = [active, other], SpaceId = active.Id, FreshOnReopen = true };
        var browser = new Browser(session, new Preferences { StartsFresh = true });
        browser.Restore();
        Assert.Equal(Address.Blank, Assert.Single(active.Tabs).Url);
        Assert.Equal("https://other.example/", Assert.Single(other.Tabs).Url);
        Assert.False(session.FreshOnReopen);
    }
}
