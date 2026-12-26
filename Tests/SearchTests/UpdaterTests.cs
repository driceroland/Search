using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class UpdaterTests
{
    [Fact]
    public void UpdatePreferencesDefaultOnAndRoundTrip()
    {
        var defaults = JsonSerializer.Deserialize<Preferences>("{}")!;
        Assert.True(defaults.InstallsUpdates);
        Assert.True(defaults.ShowsUpdateReady);
        Assert.Null(defaults.HiddenUpdateVersion);

        var prefs = JsonSerializer.Deserialize<Preferences>("""{"update.install":false,"update.notice":false,"update.notice.hidden":"1.0.31.0"}""")!;
        Assert.False(prefs.InstallsUpdates);
        Assert.False(prefs.ShowsUpdateReady);
        Assert.Equal("1.0.31.0", prefs.HiddenUpdateVersion);
        var saved = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.False(saved.InstallsUpdates);
        Assert.False(saved.ShowsUpdateReady);
        Assert.Equal(prefs.HiddenUpdateVersion, saved.HiddenUpdateVersion);
    }

    [Fact]
    public void NoticeRequiresAnActionableUpdateAndDismissesOnlyItsVersion()
    {
        var prefs = new Preferences();
        var waiting = new UpdateState(UpdateStage.Available, "Available", Version: "1.0.31.0", CanInstall: true);
        Assert.True(waiting.ShowsNotice(prefs));
        Assert.False((waiting with { CanInstall = false }).ShowsNotice(prefs));
        Assert.False((waiting with { Stage = UpdateStage.Installing }).ShowsNotice(prefs));
        var ready = waiting with { Stage = UpdateStage.Ready, CanInstall = false };
        Assert.True(ready.ShowsNotice(prefs));
        prefs.HiddenUpdateVersion = waiting.Version;
        Assert.False(waiting.ShowsNotice(prefs));
        Assert.False(ready.ShowsNotice(prefs));
        Assert.True((ready with { Version = "1.0.32.0" }).ShowsNotice(prefs));
        Assert.False((ready with { Version = null }).ShowsNotice(prefs, dismissedForSession: true));
        prefs.ShowsUpdateReady = false;
        Assert.False((ready with { Version = "1.0.32.0" }).ShowsNotice(prefs));
    }
}
