using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpaceButtonsEveryProfileTests
{
    [Fact]
    public void TheRowShowsThoseAroundTheOneOnScreen()
    {
        Assert.Equal(0..4, SpaceButtons.Around(2, 4, 9));
        Assert.Equal(0..5, SpaceButtons.Around(0, 15, 5));
        Assert.Equal(5..10, SpaceButtons.Around(7, 15, 5));
        Assert.Equal(10..15, SpaceButtons.Around(14, 15, 5));
        Assert.Equal(3..4, SpaceButtons.Around(3, 15, 1));
    }

    [Fact]
    public void ANewSpaceUsesTheCurrentProfileAndNavigationWrapsOnlyWhenRequested()
    {
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var home = browser.Space;
        var work = browser.NewSpace("Work", true);
        var other = browser.NewSpace("Research", false);
        Assert.Equal(work.Profile, other.Profile);
        Assert.NotEqual(work.Profile, home.Profile);
        Assert.Null(browser.AdjacentSpace(1));
        Assert.Same(work, browser.AdjacentSpace(-1));
        prefs.WrapSpaces = true;
        Assert.Same(home, browser.AdjacentSpace(1));
        browser.SwitchSpace(home);
        Assert.Same(other, browser.AdjacentSpace(-1));
    }
}
