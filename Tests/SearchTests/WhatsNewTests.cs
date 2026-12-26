using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class WhatsNewTests
{
    [Fact]
    public void TheNoteDefaultsOnAndTheOptOutSurvivesPreferencesSerialization()
    {
        Assert.True(Preferences.FreshInstall().UpdateNote);
        Assert.True(JsonSerializer.Deserialize<Preferences>("{}")!.UpdateNote);
        var json = JsonSerializer.Serialize(new Preferences { UpdateNote = false });
        using var settings = JsonDocument.Parse(json);
        Assert.False(settings.RootElement.GetProperty(Preferences.UpdateNoteKey).GetBoolean());
        Assert.False(JsonSerializer.Deserialize<Preferences>(json)!.UpdateNote);
    }

    [Fact]
    public void FirstRunSetsABaselineWithoutOfferingTheNoteOrUnreadIndicator()
    {
        var (first, show) = new WhatsNew.Progress().AtLaunch("1.0.9", firstRun: true, updateNote: true);
        Assert.False(show);
        Assert.Equal("1.0.9", first.SeenVersion);
        Assert.False(first.IsUnread("1.0.9"));
        Assert.Equal((first, false), first.AtLaunch("1.0.9", firstRun: false, updateNote: true));

        var (upgrade, nextShow) = first.AtLaunch("1.0.10", firstRun: false, updateNote: true);
        Assert.True(nextShow);
        Assert.True(upgrade.IsUnread("1.0.10"));
    }

    [Fact]
    public void ExistingInstallWithoutTrackingShowsOneNoteAndKeepsTheIndicatorUntilOpened()
    {
        var (upgrade, show) = new WhatsNew.Progress().AtLaunch("1.0.30", firstRun: false, updateNote: true);
        Assert.True(show);
        var restored = JsonSerializer.Deserialize<WhatsNew.Progress>(JsonSerializer.Serialize(upgrade))!;
        Assert.Equal((restored, false), restored.AtLaunch("1.0.30", firstRun: false, updateNote: true));
        Assert.True(restored.IsUnread("1.0.30"));
        Assert.False(restored.IsUnread("1.0.31"));
        Assert.Equal(restored, restored.Opened("1.0.31"));

        var opened = restored.Opened("1.0.30");
        Assert.False(opened.IsUnread("1.0.30"));
        Assert.Equal("1.0.30", opened.SeenVersion);
    }

    [Fact]
    public void OptingOutStillTracksUpdatesAndOptingBackInStartsWithTheNextUpdate()
    {
        var previous = new WhatsNew.Progress("1.0.29");
        var (upgrade, show) = previous.AtLaunch("1.0.30", firstRun: false, updateNote: false);
        Assert.False(show);
        Assert.True(upgrade.IsUnread("1.0.30"));
        Assert.Equal((upgrade, false), upgrade.AtLaunch("1.0.30", firstRun: false, updateNote: true));
        Assert.True(upgrade.AtLaunch("1.0.31", firstRun: false, updateNote: true).ShowNote);
    }

    [Fact]
    public void TestingAndDowngradesPreserveProgress()
    {
        var progress = new WhatsNew.Progress("1.0.30", "1.0.30");
        foreach (var version in new[] { "1.0.29", "1.0.30.0", "dev" })
            Assert.Equal((progress, false), progress.AtLaunch(version, firstRun: false, updateNote: true));
        Assert.Equal((progress, false), progress.AtLaunch("1.0.31", firstRun: false, updateNote: true, testing: true));
    }

    [Fact]
    public void TheUpstreamArchiveCoversEachReleaseInDescendingOrder()
    {
        var history = WhatsNew.UpstreamHistory;
        Assert.Equal(31, history.Count);
        Assert.Equal("1.0.30", history[0].Version);
        Assert.Equal("1.0", history[^1].Version);
        Assert.All(history.Zip(history.Skip(1)), pair =>
            Assert.True(Version.Parse(pair.First.Version) > Version.Parse(pair.Second.Version)));
        Assert.Contains(history[0].Fixed, change => change.Contains("macOS 15.0", StringComparison.Ordinal));
        Assert.DoesNotContain(WhatsNew.CurrentWindowsRelease.Highlights,
            item => (item.Title + item.Detail).Contains("macOS", StringComparison.Ordinal));
    }
}
