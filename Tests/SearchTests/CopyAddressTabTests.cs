using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CopyAddressTabTests
{
    [Fact]
    public void FrontPeekExplicitAndSelectedUrlsFollowDifferentRules()
    {
        var prefs = new Preferences { NewTabPosition = NewTabPlacement.End };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var blank = browser.Active!;
        var one = browser.Open("https://one.test/");
        var two = browser.Open("https://two.test/");
        var peek = new Tab { Url = "https://peek.test/" };
        browser.ExtendSelection(one, false);
        Assert.Equal([one.Url], browser.AddressesToCopy(peek, one));
        Assert.Same(two, browser.Active);
        Assert.Equal([two.Url], browser.AddressesToCopy(browser.Active));
        Assert.Equal([peek.Url], browser.AddressesToCopy(peek));
        prefs.CopySelectedAddresses = true;
        Assert.Equal([one.Url, two.Url], browser.AddressesToCopy(peek));
        Assert.Equal([one.Url], browser.AddressesToCopy(two, one));
        browser.Select(two);
        browser.ExtendSelection(blank, false);
        Assert.Equal([peek.Url], browser.AddressesToCopy(peek));
        Assert.Empty(browser.AddressesToCopy(blank));
    }
}
