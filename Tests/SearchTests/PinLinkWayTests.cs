using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinLinkWayTests
{
    private static readonly Uri Page = new("https://x.com/someone/status/1");
    private static readonly Uri Article = new("https://news.example/story");

    [Fact]
    public void TargetBlankUsesTabsBeforePeeks()
    {
        var tco = new Uri("https://t.co/abc123");
        Assert.Equal(PinWay.Tab, Peek.Route(tco, Page, true, true, true));
        Assert.Equal(PinWay.Tab, Peek.Route(tco, null, true, true, true));
        Assert.Equal(PinWay.Peek, Peek.Route(tco, null, true, true, false));
        Assert.Equal(PinWay.Tab, Peek.Route(tco, null, true, false, false));
    }

    [Fact]
    public void NewWindowsNeverPeekAtBlankPages()
    {
        Assert.Equal(PinWay.Tab, Peek.Route(new("https://x.com/i/redirect?url=elsewhere"), null, true, true, true));
        Assert.Equal(PinWay.Tab, Peek.Route(Article, null, true, true, true));
        Assert.Equal(PinWay.Peek, Peek.Route(Article, null, true, true, false));
        Assert.Equal(PinWay.Tab, Peek.Route(new(Address.Blank), null, true, true, false));
    }

    [Theory]
    [InlineData("https://accounts.example/login")]
    [InlineData("https://idp.example/welcome")]
    [InlineData("https://x.com/authorize.php")]
    [InlineData("https://example.test/LOGIN")]
    [InlineData("https://x.com/someone/status/1#reply")]
    public void SignInsAndFragmentsStayInThePin(string url) =>
        Assert.Equal(PinWay.Stays, Peek.Route(new(url), Page, false, true, true));

    [Fact]
    public void RegularLinksAndRedirectsUseTheCurrentSetting()
    {
        Assert.Equal(PinWay.Tab, Peek.Route(Article, Page, false, true, true));
        Assert.Equal(PinWay.Tab, Peek.Route(new("https://t.co/abc"), Page, false, true, true));
        Assert.Equal(PinWay.Peek, Peek.Route(Article, Page, false, true, false));
        Assert.Equal(PinWay.Stays, Peek.Route(new("https://x.com/home"), Page, false, true, false));
        Assert.Equal(PinWay.Stays, Peek.Route(new("https://mobile.x.com/a"), Page, false, true, false));
        Assert.Equal(PinWay.Tab, Peek.Route(new("https://x.com/explore"), Page, false, true, true));
        Assert.Equal(PinWay.Stays, Peek.Route(Article, Page, false, false, false));
        var prefs = new Preferences();
        Assert.Equal(PinWay.Peek, Peek.Route(Article, Page, false, true, prefs.PinLinksOpenTabs));
        prefs.PinLinksOpenTabs = true;
        Assert.Equal(PinWay.Tab, Peek.Route(Article, Page, false, true, prefs.PinLinksOpenTabs));
    }
}
