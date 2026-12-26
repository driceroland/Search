using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpotifyTests
{
    private readonly SpotifyPlayer player = new();
    private readonly SpotifyTrack song = new("A title", "An artist");
    private void Playing() => player.Apply(player.BeginQuery(), SpotifyStatus.Playing, song);

    [Fact]
    public void WindowsMediaLookupAcceptsOnlyTheSpotifyApp()
    {
        Assert.True(SpotifyPlayer.OwnsSession("Spotify.exe"));
        Assert.True(SpotifyPlayer.OwnsSession("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify"));
        Assert.False(SpotifyPlayer.OwnsSession("SpotifyHelper.exe"));
        Assert.False(SpotifyPlayer.OwnsSession("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Other"));
        Assert.False(SpotifyPlayer.OwnsSession("msedge.exe"));
        Assert.False(SpotifyPlayer.OwnsSession(null));
    }

    [Fact]
    public void PlayerNeedsTheSettingAndTheFullColumn()
    {
        var prefs = new Preferences();
        Assert.False(SpotifyPlayer.HasRoom(prefs));
        Assert.Equal(SpotifyRowStyle.Thin, prefs.SpotifyRowStyle);
        prefs.ShowsSpotifyPlayer = true;
        prefs.SpotifyRowStyle = SpotifyRowStyle.AlbumArt;
        var json = System.Text.Json.JsonSerializer.Serialize(prefs);
        prefs = System.Text.Json.JsonSerializer.Deserialize<Preferences>(json)!;
        Assert.Equal(SpotifyRowStyle.AlbumArt, prefs.SpotifyRowStyle);
        Assert.True(SpotifyPlayer.HasRoom(prefs));
        prefs.ShowsPlayer = false;
        Assert.False(SpotifyPlayer.HasRoom(prefs));
        prefs.ShowsPlayer = true;
        prefs.Layout = TabLayout.AcrossTop;
        Assert.False(SpotifyPlayer.HasRoom(prefs));
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Icons;
        Assert.False(SpotifyPlayer.HasRoom(prefs));
    }

    [Fact]
    public void TrackChangesUpdateTheLabelAndEmptyArtistsAddNothing()
    {
        Playing();
        Assert.Equal("A title · An artist", player.Label);
        player.Apply(player.BeginQuery(), SpotifyStatus.Playing, new SpotifyTrack("Instrumental", ""));
        Assert.Equal("Instrumental", player.Label);
        Assert.True(player.ShowsRow);
    }

    [Fact]
    public void PauseAndPlayFromTheRowAndTrackChangesWhilePaused()
    {
        Playing();
        Assert.False(player.Command(SpotifyCommand.Play));
        Assert.True(player.Command(SpotifyCommand.Pause));
        Assert.True(player.PausedFromHere);
        player.Apply(player.BeginQuery(), SpotifyStatus.Paused);
        Assert.True(player.ShowsRow);
        Assert.True(player.Command(SpotifyCommand.Previous));
        Assert.True(player.Command(SpotifyCommand.Next));
        Assert.True(player.Command(SpotifyCommand.Play));
        Assert.False(player.PausedFromHere);
        Assert.True(player.ShowsRow);
        player.Apply(player.BeginQuery(), SpotifyStatus.Paused);
        Assert.False(player.ShowsRow);
    }

    [Fact]
    public void AnInFlightQueryCannotUndoPauseOrReset()
    {
        Playing();
        var stale = player.BeginQuery();
        player.Command(SpotifyCommand.Pause);
        Assert.False(player.Apply(stale, SpotifyStatus.Playing, song));
        Assert.True(player.PausedFromHere);
        Assert.True(player.ShowsRow);
        stale = player.BeginQuery();
        player.Reset();
        Assert.False(player.Apply(stale, SpotifyStatus.Playing, song));
        Assert.False(player.ShowsRow);
    }

    [Fact]
    public void CloseWhilePlayingHidesUntilAnotherTrackStarts()
    {
        Playing();
        player.Close();
        Assert.False(player.ShowsRow);
        player.Apply(player.BeginQuery(), SpotifyStatus.Paused);
        Playing();
        Assert.False(player.ShowsRow);
        player.Apply(player.BeginQuery(), SpotifyStatus.Playing, new SpotifyTrack("Other", "Artist"));
        Assert.True(player.ShowsRow);
        Playing();
        Assert.True(player.ShowsRow);
    }

    [Fact]
    public void CloseWhilePausedStaysGoneOnlyUntilPlayback()
    {
        Playing();
        player.Command(SpotifyCommand.Pause);
        player.Close();
        Assert.False(player.ShowsRow);
        Assert.False(player.PausedFromHere);
        Playing();
        Assert.True(player.ShowsRow);
    }

    [Theory]
    [InlineData(SpotifyStatus.Denied)]
    [InlineData(SpotifyStatus.Stopped)]
    [InlineData(SpotifyStatus.NotRunning)]
    public void UnavailableAppHidesTheRowAndRefusesCommands(SpotifyStatus unavailable)
    {
        Playing();
        player.Apply(player.BeginQuery(), unavailable);
        Assert.False(player.ShowsRow);
        Assert.Null(player.Track);
        Assert.Equal(unavailable == SpotifyStatus.Denied, player.AccessDenied);
        foreach (var command in Enum.GetValues<SpotifyCommand>()) Assert.False(player.Command(command));
        Playing();
        Assert.False(player.AccessDenied);
        Assert.True(player.ShowsRow);
    }

    [Fact]
    public void BusyAppKeepsTheLastKnownLabel()
    {
        Playing();
        player.Apply(player.BeginQuery(), SpotifyStatus.Failed);
        Assert.True(player.ShowsRow);
        Assert.Equal(song, player.Track);
    }
}
