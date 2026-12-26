using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class MutedTabRestoreTests
{
    [Fact]
    public void MutePersistsWhilePlaybackDoesNot()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        browser.Active!.Url = "https://example.org/";
        var muted = browser.Open("https://example.org/muted", select: false);
        muted.Muted = muted.PlayingAudio = true;
        var json = System.Text.Json.JsonSerializer.Serialize(browser.Session.Snapshot());
        var restored = new Browser(System.Text.Json.JsonSerializer.Deserialize<WindowSession>(json)!, new());
        restored.Restore();
        var sleeping = Assert.Single(restored.Space.Tabs, tab => tab.Id == muted.Id);
        Assert.True(sleeping.Muted);
        Assert.True(sleeping.Waiting);
        Assert.False(sleeping.PlayingAudio);
        Assert.False(restored.Active!.Muted);
        Assert.False(System.Text.Json.JsonSerializer.Deserialize<Tab>("{}")!.Muted);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void ClosedTabsKeepTheirIndividualMuteState(bool group)
    {
        var browser = new Browser(new WindowSession(), new() { CloseGroupedTabs = group });
        browser.Restore();
        var muted = browser.Open("https://example.org/muted");
        muted.Muted = true;
        var unmuted = browser.Open("https://example.org/unmuted");
        muted.GroupId = unmuted.GroupId = Guid.NewGuid();
        browser.Close(muted);
        if (!group) browser.Close(unmuted);
        Assert.Single(browser.Space.Tabs);
        Assert.NotNull(browser.Reopen());
        if (!group) Assert.NotNull(browser.Reopen());
        Assert.Null(browser.Reopen());
        var reopened = browser.Space.Tabs;
        Assert.True(reopened.Single(tab => tab.Id == muted.Id).Muted);
        Assert.False(reopened.Single(tab => tab.Id == unmuted.Id).Muted);
    }
}
