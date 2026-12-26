using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class MediaKeysKeeperTests
{
    private readonly MediaKeysKeeper<object> keeper = new();
    private readonly object first = new();
    private readonly object second = new();

    private void Pause(object tab, long at = 0)
    {
        keeper.Heard(tab, true, at);
        keeper.Heard(tab, false, at);
    }

    [Fact]
    public void InFrontThePausedTabKeepsTheKeysForGood()
    {
        Pause(first);
        keeper.Refresh(10_000, true, false);
        Assert.True(keeper.Keeping);
        Assert.Null(keeper.Deadline);
        keeper.Refresh(100_000, true, false);
        Assert.Same(first, keeper.Target);
    }

    [Fact]
    public void InTheBackgroundTheTenSecondsStillHandThemBack()
    {
        Pause(first, 9);
        keeper.Refresh(10_008, false, false);
        Assert.Same(first, keeper.Target);
        Assert.False(keeper.Playing);
        Assert.False(keeper.Keeping);
        keeper.Refresh(10_009, false, false);
        Assert.Null(keeper.Target);
        keeper.Refresh(12_000, true, false);
        Assert.Null(keeper.Target);
    }

    [Fact]
    public void GoingToTheBackgroundHandsBackTheKeptTab()
    {
        Pause(first);
        keeper.Refresh(10_000, true, false);
        keeper.Refresh(10_001, false, false);
        Assert.Null(keeper.Target);
        Assert.False(keeper.Keeping);
    }

    [Fact]
    public void OnlyTheTabPausedLastKeepsThem()
    {
        Pause(first);
        Pause(second, 5_000);
        keeper.Refresh(10_000, true, false);
        Assert.False(keeper.Keeping);
        Assert.Same(second, keeper.Target);
        keeper.Refresh(15_000, true, false);
        Assert.True(keeper.Keeping);
        Pause(first, 15_001);
        Assert.Same(first, keeper.Target);
        Assert.False(keeper.Keeping);
    }

    [Fact]
    public void PlayingAgainEndsTheKeeping()
    {
        Pause(first);
        keeper.Refresh(10_000, true, false);
        keeper.Heard(first, true, 11_000);
        keeper.Refresh(20_000, false, false);
        Assert.True(keeper.Playing);
        Assert.False(keeper.Keeping);
        Assert.Same(first, keeper.Target);
        Assert.Null(keeper.Paused);
    }

    [Fact]
    public void ComingToTheFrontDuringTheWaitKeepsTheTab()
    {
        Pause(first);
        keeper.Refresh(500, false, false);
        keeper.Refresh(10_000, true, false);
        Assert.True(keeper.Keeping);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void ChangingKeepInBackgroundRechecksTheCurrentTab(bool inFront)
    {
        Pause(first);
        keeper.Refresh(10_000, false, true);
        Assert.True(keeper.Keeping);
        keeper.Refresh(12_000, inFront, false);
        Assert.Equal(inFront, keeper.Keeping);
        keeper.Refresh(13_000, false, false);
        Assert.Null(keeper.Target);
    }

    [Fact]
    public void PlayingMediaWinsOverAnyBackgroundPause()
    {
        keeper.Heard(first, true, 0);
        Pause(second, 1_000);
        keeper.Refresh(11_000, false, true);
        Assert.True(keeper.Playing);
        Assert.Same(first, keeper.Target);
        keeper.Forget(first);
        Assert.False(keeper.Playing);
        Assert.Same(second, keeper.Target);
        keeper.Forget(second);
        Assert.Null(keeper.Target);
    }

    [Fact]
    public void NavigationAndRepeatedSilenceCannotCreateOrRenewAPause()
    {
        keeper.Heard(first, false, 1_000);
        Assert.Null(keeper.Deadline);
        Pause(first, 2_000);
        keeper.Heard(first, false, 11_000);
        Assert.Equal(12_000, keeper.Deadline);
        keeper.Forget(first);
        Assert.Null(keeper.Deadline);
        Assert.Null(keeper.Target);
    }

    [Fact]
    public void PausedPictureInPictureRemainsControllableWhileVisible()
    {
        Pause(first);
        keeper.Refresh(11_000, false, false, inPicture: true);
        Assert.Same(first, keeper.Target);
        keeper.Refresh(11_001, false, false, inPicture: false);
        Assert.Null(keeper.Target);
    }

    [Fact]
    public void KeepMediaKeysIsOffByDefaultAndSurvivesSaving()
    {
        var prefs = new Preferences();
        Assert.False(prefs.KeepsMediaKeys);
        prefs.KeepsMediaKeys = true;
        Assert.True(JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!.KeepsMediaKeys);
    }
}
