using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class NewTabAndEscapeTests
{
    [Fact]
    public void AnEmptyTabIsReusedUntilTextIsTyped()
    {
        var prefs = new Preferences();
        Assert.False(prefs.NewTabEveryTime);
        Assert.False(prefs.EscapeStopsLoading);
        var browser = new Browser(new(), prefs);
        browser.Restore();
        var first = browser.Active!;
        Assert.Same(first, browser.LaunchTab());
        first.Draft = "weather in hel";
        var second = browser.LaunchTab();
        Assert.NotSame(first, second);
        Assert.Empty(second.Draft);
        Assert.Same(second, browser.LaunchTab());
        browser.Select(first);
        Assert.Equal("weather in hel", first.Draft);
        Assert.DoesNotContain(first.Draft, System.Text.Json.JsonSerializer.Serialize(browser.Session.Snapshot()));
        prefs.NewTabEveryTime = true;
        for (var i = 0; i < 3; i++) browser.LaunchTab();
        Assert.Equal(5, browser.Space.Tabs.Count);
        prefs.NewTabsPrivate = true;
        Assert.True(browser.LaunchTab().Private);
        Assert.False(browser.Open("https://example.org/").Private);
    }
}
