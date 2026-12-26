using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinCommandClickTests
{
    private const string Home = "https://example.com/";
    private const string Article = "https://example.com/article";

    [Theory]
    [InlineData(false, false)]
    [InlineData(true, false)]
    [InlineData(true, true)]
    public void TheLooseTabKeepsItsPageWhileTheReplacementKeepsThePin(bool otherActive, bool listed)
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var tab = browser.Active!;
        tab.Url = Home;
        var folder = listed ? Guid.NewGuid() : (Guid?)null;
        tab.SetPin(true, listed, folder);
        tab.PinLetter = "E";
        tab.Name = "Custom name";
        tab.Url = Article;
        var other = otherActive ? browser.Open("https://other.example/") : null;
        var pin = browser.ControlClickPin(tab)!;
        Assert.NotSame(tab, pin);
        Assert.Same(pin, browser.Space.Tabs[0]);
        Assert.Same(tab, browser.Space.Tabs[1]);
        Assert.Same(other ?? pin, browser.Active);
        Assert.True(pin.Pinned);
        Assert.Equal(Home, pin.PinHome);
        Assert.Equal(Home, pin.Url);
        Assert.Equal(folder, pin.GroupId);
        Assert.Equal("Custom name", pin.Name);
        Assert.Equal("E", pin.PinLetter);
        Assert.False(tab.IsPin);
        Assert.False(tab.PinnedAsRow);
        Assert.Null(tab.PinHome);
        Assert.Null(tab.Name);
        Assert.Null(tab.GroupId);
        Assert.Equal(Article, tab.Url);
    }

    [Fact]
    public void AtHomeThePinStaysSelectedAndTheCopyOpensInTheBackground()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var tab = browser.Active!;
        tab.Url = Home;
        tab.SetPin(true);
        var copy = browser.ControlClickPin(tab)!;
        Assert.Equal(Home, copy.Url);
        Assert.Same(tab, browser.Active);
        Assert.True(tab.Pinned);
        Assert.False(copy.IsPin);
    }

    [Fact]
    public void TheDefaultControlClickExtendsSelection()
    {
        var prefs = new Preferences();
        Assert.False(prefs.PinControlNewTab);
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var tab = browser.Active!;
        tab.Url = Home;
        tab.SetPin(true);
        var other = browser.Open(Article);
        browser.ExtendSelection(tab, false);
        Assert.True(browser.Selection.SetEquals([tab.Id, other.Id]));
        browser.ExtendSelection(tab, false);
        Assert.Empty(browser.Selection);
    }
}
