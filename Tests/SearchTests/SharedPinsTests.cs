using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SharedPinsTests
{
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void PinsKeepTheirSiteGovernsRestorationAndClosing(bool keepSite)
    {
        var prefs = new Preferences { PinsPeek = keepSite, PinsGoHome = keepSite };
        var session = new WindowSession();
        var browser = new Browser(session, prefs);
        browser.Restore();
        const string home = "https://example.test/home";
        const string article = "https://example.test/article";
        var pin = browser.Open(home);
        pin.SetPin(true);
        pin.Url = article;
        browser.Restore();
        Assert.Equal(keepSite ? home : article, pin.Url);
        pin.Url = article;
        pin.ScrollY = 54;
        browser.PutDownPin(pin);
        Assert.True(pin.PutDown);
        Assert.False(browser.CanClose(pin));
        Assert.Equal(keepSite ? home : article, pin.Url);
        Assert.Equal(keepSite ? 0 : 54, pin.ScrollY);
        Assert.Equal(home, pin.PinHome);
    }

    [Fact]
    public void SameTabFollowsTheProfileOnlyWhenEnabled()
    {
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var original = browser.Space;
        var shared = browser.Open("https://example.test/playing");
        shared.SharedPinUrl = "https://example.test/";
        var reading = browser.NewSpace("Reading", false);
        Assert.DoesNotContain(shared, reading.Tabs);
        Assert.Same(shared, original.Active);
        prefs.PinsSameTab = true;
        browser.SwitchSpace(original);
        browser.SwitchSpace(reading);
        Assert.Contains(shared, reading.Tabs);
        Assert.DoesNotContain(shared, original.Tabs);
        Assert.Equal(Address.Blank, browser.Active!.Url);
        var other = browser.NewSpace("Club", true);
        Assert.DoesNotContain(shared, other.Tabs);
        Assert.Contains(shared, reading.Tabs);
        browser.SwitchSpace(original);
        Assert.Same(shared, browser.Active);
        Assert.Equal("https://example.test/playing", browser.Active!.Url);
    }

    [Fact]
    public void ExchangingLivePagesPreservesSelectionAndSplitSlots()
    {
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var first = browser.Space;
        var a = browser.Active!;
        var one = browser.Open("https://example.test/1");
        one.SharedPinUrl = "https://example.test/";
        browser.Split(a, one);
        var second = browser.NewSpace("Second", false);
        var b = browser.Active!;
        var two = browser.Open("https://example.test/2");
        two.SharedPinUrl = one.SharedPinUrl;
        browser.Split(b, two);
        prefs.PinsSameTab = true;
        browser.SwitchSpace(first);
        Assert.Same(two, browser.Active);
        Assert.Equal([a.Id, two.Id], first.Panes);
        Assert.Equal([b.Id, one.Id], second.Panes);
        Assert.Same(one, second.Active);
        browser.SwitchSpace(second);
        Assert.Same(two, browser.Active);
        Assert.Equal([b.Id, two.Id], second.Panes);
    }

    [Fact]
    public void APrivatePageIsNeverExchanged()
    {
        var prefs = new Preferences { PinsSameTab = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var page = browser.Open("https://private.test/", isPrivate: true);
        page.SharedPinUrl = page.Url;
        var second = browser.NewSpace("Second", false);
        Assert.DoesNotContain(page, second.Tabs);
        Assert.DoesNotContain(browser.Session.Snapshot().Spaces.SelectMany(space => space.Tabs), t => t.Id == page.Id);
    }
}
