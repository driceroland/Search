using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ClearRecentlyClosedTests
{
    [Fact]
    public void ClearingOnlyRecentEntriesLeavesOlderOnes()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var old = browser.Open("https://old.test/");
        browser.CloseOne(old);
        var cutoff = DateTimeOffset.UtcNow;
        if (cutoff == browser.RecentlyClosed[0].At) cutoff = cutoff.AddTicks(1);
        Assert.True(SpinWait.SpinUntil(() => DateTimeOffset.UtcNow >= cutoff, 1000));
        browser.CloseOne(browser.Open("https://new.test/"));
        browser.ForgetClosedPages("Default", cutoff);
        Assert.Single(browser.RecentlyClosed);
        Assert.Same(old, browser.Reopen());
    }

    [Fact]
    public void ClearingProfileHistoryOmitsOtherProfilesAndPrivateTabs()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var first = browser.Space;
        browser.CloseOne(browser.Open("https://example.org/"));
        browser.CloseOne(browser.Open("https://private.test/", isPrivate: true));
        Assert.Single(browser.RecentlyClosed);
        browser.NewSpace("Other", true);
        Assert.Empty(browser.RecentlyClosed);
        var other = browser.Open("https://other.test/");
        browser.CloseOne(other);
        browser.ForgetClosedPages(first.Profile, DateTimeOffset.MinValue);
        Assert.Same(other, browser.Reopen());
        browser.SwitchSpace(first);
        Assert.Empty(browser.RecentlyClosed);
        Assert.Null(browser.Reopen());
    }
}
