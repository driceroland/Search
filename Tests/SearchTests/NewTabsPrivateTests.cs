using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class NewTabsPrivateTests
{
    [Fact]
    public void TheDefaultAndTheBlankLeftWhenTheLastTabClosesAreRegular()
    {
        var prefs = new Preferences { KeepWindowOpen = true };
        Assert.False(prefs.NewTabsPrivate);
        Assert.False(prefs.PrivateTabsInSeparateWindow);
        var browser = new Browser(new(), prefs);
        browser.Restore();
        Assert.False(browser.LaunchTab().Private);
        prefs.NewTabsPrivate = true;
        var tab = browser.LaunchTab();
        Assert.True(tab.Private);
        Assert.Same(tab, Assert.Single(browser.Space.Tabs));
        Assert.Same(tab, browser.LaunchTab());
        browser.Close(tab);
        Assert.False(Assert.Single(browser.Space.Tabs).Private);
        Assert.Null(browser.Reopen());
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void ARegularPageAndItsDraftSurvivePrivateLaunch(bool floating)
    {
        var prefs = new Preferences { NewTabsPrivate = true, FloatingNewTab = floating };
        var browser = new Browser(new(), prefs);
        browser.Restore();
        var regular = browser.Active!;
        regular.Draft = "regular words";
        var first = browser.LaunchTab();
        Assert.True(first.Private);
        Assert.Equal("regular words", regular.Draft);
        Assert.Contains(regular, browser.Space.Tabs);
        first.Draft = "private words";
        var next = browser.LaunchTab();
        Assert.NotSame(first, next);
        Assert.True(next.Private);
        var saved = Assert.Single(browser.Session.Snapshot().Spaces).Tabs;
        Assert.Equal(regular.Id, Assert.Single(saved).Id);
        Assert.DoesNotContain("private words", System.Text.Json.JsonSerializer.Serialize(browser.Session.Snapshot()));
        Assert.False(browser.Open().Private);
    }

    [Fact]
    public void GroupedAndSplitBlanksStayInPlace()
    {
        var browser = new Browser(new(), new() { NewTabsPrivate = true });
        browser.Restore();
        var tab = browser.Active!;
        tab.GroupId = Guid.NewGuid();
        Assert.True(browser.LaunchTab().Private);
        Assert.Contains(tab, browser.Space.Tabs);
        tab.GroupId = null;
        var partner = browser.Open("https://example.test/");
        Assert.True(browser.Split(tab, partner));
        browser.Select(tab);
        Assert.True(browser.LaunchTab().Private);
        Assert.Contains(tab, browser.Space.Tabs);
        Assert.Single(browser.Space.Splits);
    }

    [Fact]
    public void DedicatedPrivateWindowCannotCreateRegularTabsOrReopenClosedOnes()
    {
        var prefs = new Preferences { KeepWindowOpen = true };
        var browser = new Browser(new() { PrivateWindow = true }, prefs);
        browser.Restore();
        Assert.True(browser.Active!.Private);
        var linked = browser.Open("https://private.example/");
        Assert.True(linked.Private);
        var blank = browser.LaunchTab();
        Assert.True(blank.Private);
        browser.Close(linked);
        browser.Close(blank);
        Assert.Empty(browser.Space.Tabs);
        Assert.Null(browser.Reopen());
    }
}
