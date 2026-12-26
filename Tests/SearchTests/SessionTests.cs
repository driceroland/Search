using Search.Core;
using Xunit;

namespace Search.Tests;

// Models the scenarios in Tests/split_view.py, Tests/profiles.py and Tests/private_tab_window.py.
public sealed class SessionTests
{
    [Fact]
    public void SplitsKeepFourLiveTabsAndPreserveFocusOnCloseAndSeparate()
    {
        var browser = MakeBrowser();
        var first = browser.Active!;
        var second = browser.Open("https://one.example/");
        var third = browser.Open("https://two.example/");
        var fourth = browser.Open("https://three.example/");
        var fifth = browser.Open("https://four.example/");
        Assert.True(browser.Split(first, second));
        Assert.True(browser.Split(second, third));
        Assert.True(browser.Split(third, fourth));
        Assert.False(browser.Split(fourth, fifth));
        Assert.Equal(fourth, browser.Active);
        Assert.Equal(new[] { first.Id, second.Id, third.Id, fourth.Id }, browser.Space.Panes);
        browser.Close(third);
        Assert.Equal(new[] { first.Id, second.Id, fourth.Id }, browser.Space.Panes);
        browser.Close(fourth);
        Assert.Equal(second, browser.Active);
        browser.Separate();
        Assert.Single(browser.Space.Panes);
        Assert.Equal(3, browser.Space.Tabs.Count);
        Assert.Equal(fourth, browser.Reopen());
    }

    [Fact]
    public void ClosingAndRestoringTabsNeverPersistsPrivatePages()
    {
        var browser = MakeBrowser();
        var regular = browser.Open("https://regular.example/");
        var first = browser.Open("https://private.example/", isPrivate: true);
        var second = browser.Open("https://private2.example/", isPrivate: true);
        Assert.True(browser.Split(first, second));
        Assert.False(browser.Split(first, regular));
        var snapshot = browser.Session.Snapshot();
        var space = Assert.Single(snapshot.Spaces);
        Assert.Empty(space.Splits);
        Assert.All(space.Tabs, tab => Assert.False(tab.Private));
        Assert.NotNull(space.Active);
        browser.Close(second);
        browser.Close(first);
        Assert.Null(browser.Reopen());
    }

    [Fact]
    public void FocusAndTabsRemainLocalToTheirSpace()
    {
        var browser = MakeBrowser();
        var original = browser.Space;
        var page = browser.Open("https://work.example/");
        var second = browser.NewSpace("Work", separateProfile: true);
        Assert.NotEqual(original.Profile, second.Profile);
        Assert.Equal(Address.Blank, browser.Active!.Url);
        Assert.Throws<ArgumentException>(() => browser.Select(page));
        browser.SwitchSpace(original);
        Assert.Equal(page, browser.Active);
        browser.SwitchSpace(second);
        Assert.Single(browser.Space.Tabs);
    }

    [Fact]
    public void ClosingAGroupClosesOnlyThatGroupAndOffersTheTabsToReopen()
    {
        var browser = MakeBrowser(new Preferences { CloseGroupedTabs = true });
        var ordinary = browser.Active!;
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        var first = browser.Open("https://example.test/first");
        var second = browser.Open("https://example.test/second");
        first.GroupId = second.GroupId = group.Id;
        Assert.Equal(2, browser.Close(second).Count);
        Assert.Equal(ordinary, browser.Active);
        Assert.Equal(first, browser.Reopen());
        Assert.Equal([ordinary, first, second], browser.Space.Tabs);
        Assert.Null(browser.Reopen());
    }

    [Fact]
    public void RestoreDiscardsInvalidOrOverlappingSplitMembers()
    {
        var browser = MakeBrowser();
        var a = browser.Active!;
        var b = browser.Open();
        var c = browser.Open();
        browser.Space.Splits = [[a.Id, a.Id, Guid.NewGuid(), b.Id], [b.Id, c.Id]];
        browser.Space.Validate();
        Assert.Equal(new[] { a.Id, b.Id }, Assert.Single(browser.Space.Splits));
    }

    private static Browser MakeBrowser(Preferences? preferences = null)
    {
        var browser = new Browser(new WindowSession(), preferences ?? new Preferences());
        browser.Restore();
        return browser;
    }
}
