using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SwipeBackClosesTests
{
    [Fact]
    public void TheThreeSettingsDefaultOnAndKeepTheirReleaseKeys()
    {
        var defaults = JsonSerializer.Deserialize<Preferences>("{}")!;
        Assert.True(defaults.SwipeBackCloses);
        Assert.True(defaults.SwipeTaps);
        Assert.True(defaults.HoldsSwipeHistory);

        var disabled = JsonSerializer.Deserialize<Preferences>("""
            { "tabs.swipeBackCloses": false, "swipe.taps": false, "swipe.history": false }
            """)!;
        Assert.False(disabled.SwipeBackCloses);
        Assert.False(disabled.SwipeTaps);
        Assert.False(disabled.HoldsSwipeHistory);
        using var roundTrip = JsonDocument.Parse(JsonSerializer.Serialize(disabled));
        foreach (var key in new[] { Swipe.CloseKey, Swipe.TapsKey, Swipe.HistoryKey })
            Assert.False(roundTrip.RootElement.GetProperty(key).GetBoolean());
    }

    [Fact]
    public void OnlyAnUnpinnedLinkTabInAnOrdinaryWindowCanClose()
    {
        var prefs = new Preferences();
        var ordinary = new Tab();
        var link = new Tab { LinkOpener = ordinary.Id };
        Assert.True(Swipe.CanClose(prefs, link, auxiliaryPage: false));
        Assert.False(Swipe.CanClose(prefs, ordinary, auxiliaryPage: false));
        Assert.False(Swipe.CanClose(prefs, link, auxiliaryPage: true));
        link.SetPin(true);
        Assert.False(Swipe.CanClose(prefs, link, auxiliaryPage: false));
        link.SetPin(false);
        prefs.SwipeBackCloses = false;
        Assert.False(Swipe.CanClose(prefs, link, auxiliaryPage: false));
        prefs.SwipeBackCloses = true;
        Assert.True(Swipe.CanClose(prefs, link, auxiliaryPage: false));
    }

    [Fact]
    public void TheSwipeOriginSurvivesSwitchingAwayAndClosingReturnsToTheLastViewedTab()
    {
        var prefs = new Preferences { CloseToPreviousTab = false, NewTabPosition = NewTabPlacement.End };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var a = browser.Active!;
        var b = browser.Open("about:blank#b");
        var link = browser.OpenLink(b, new Uri("about:blank#link"), controlClick: false, foreground: true);
        browser.Select(a);
        browser.Select(link);
        var behind = browser.Open("about:blank#unseen", select: false);
        a.LastUsed = DateTimeOffset.UtcNow - TimeSpan.FromMinutes(1);
        b.LastUsed = a.LastUsed - TimeSpan.FromMinutes(1);

        Assert.Null(link.OpenedFrom);
        Assert.Equal(b.Id, link.LinkOpener);
        Assert.False(behind.Looked);
        Assert.True(behind.LastUsed > a.LastUsed);
        Assert.True(Swipe.CanClose(prefs, link, auxiliaryPage: false));
        browser.CloseOne(link, goingBack: true);
        Assert.DoesNotContain(link, browser.Space.Tabs);
        Assert.Same(a, browser.Active);
    }

    [Theory]
    [InlineData(true, true, true, true, SwipeAction.Back)]
    [InlineData(true, false, true, true, SwipeAction.CloseTab)]
    [InlineData(true, false, false, false, SwipeAction.None)]
    [InlineData(false, false, true, true, SwipeAction.Forward)]
    [InlineData(false, false, false, true, SwipeAction.None)]
    public void BrowserHistoryTakesPrecedenceAndOnlyBackCanClose(
        bool back, bool hasBack, bool hasForward, bool closesTab, SwipeAction expected)
    {
        Assert.Equal(expected, Swipe.Destination(back, hasBack, hasForward, closesTab));
    }

    [Fact]
    public void VerticalDiagonalAndPinchInputRejectTheSwipe()
    {
        var vertical = new SwipePull(0);
        vertical.Move(4, 8, 1);
        vertical.Move(100, 8, 1);
        Assert.False(vertical.Commits(100));

        var diagonal = new SwipePull(0);
        diagonal.Move(12, 3, 1);
        diagonal.Move(45, 50, 1);
        Assert.False(diagonal.Commits(100));

        var pinch = new SwipePull(0);
        pinch.Move(80, 0, 1);
        pinch.Move(86, 0, 1.08);
        Assert.False(pinch.Commits(100));
    }

    [Fact]
    public void AQuickFlickCanCommitAndAReversedSwipeDisarms()
    {
        var flick = new SwipePull(0);
        flick.Move(-40, 4, 1);
        Assert.False(flick.Back);
        Assert.False(flick.Armed);
        Assert.True(flick.Commits(150));
        Assert.False(flick.Commits(251));

        var pull = new SwipePull(0);
        pull.Move(110, 0, 1);
        Assert.True(pull.Armed);
        pull.Move(86, 0, 1);
        Assert.False(pull.Armed);
        Assert.False(pull.Commits(180));
        pull.Move(101, 0, 1);
        Assert.True(pull.Armed);
    }

    [Theory]
    [InlineData(true, 7, 6, 7)]
    [InlineData(false, 0, 0, 1)]
    public void HeldHistoryKeepsAtMostEightEntriesAndStartsAtTheNearest(bool back, int initial, int down, int up)
    {
        var pull = new SwipePull(0);
        Assert.False(pull.OpenHistory(10));
        pull.Move(back ? 80 : -80, 0, 1);
        Assert.False(pull.OpenHistory(1));
        Assert.True(pull.OpenHistory(10));
        Assert.Equal(8, pull.HistoryCount);
        Assert.Equal(initial, pull.Picked);
        pull.Move(back ? 80 : -80, 22, 1);
        Assert.Equal(down, pull.Picked);
        pull.Move(back ? 80 : -80, 0, 1);
        Assert.Equal(up, pull.Picked);
        Assert.True(pull.Commits(1000));
    }
}
