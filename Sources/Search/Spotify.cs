namespace Search.Core;

public enum SpotifyRowStyle { Thin, AlbumArt }
public enum SpotifyCommand { Previous, Pause, Play, Next }
public enum SpotifyStatus { NotRunning, Playing, Paused, Stopped, Denied, Failed }

public sealed record SpotifyTrack(string Title, string Artist)
{
    public string Label => Artist.Length == 0 ? Title : Title + " · " + Artist;
}

/// The desktop session belongs to Spotify. Search keeps only the last playing title
/// and whether the pause or dismissal was requested from our own row.
public sealed class SpotifyPlayer
{
    public static readonly TimeSpan Interval = TimeSpan.FromMilliseconds(1500);
    public SpotifyStatus State { get; private set; } = SpotifyStatus.NotRunning;
    public SpotifyTrack? Track { get; private set; }
    public bool PausedFromHere { get; private set; }
    public bool AccessDenied { get; private set; }
    public string Label => Track?.Label ?? "Spotify";
    public bool ShowsRow => Track != null && hidden != Track &&
        (State == SpotifyStatus.Playing || State == SpotifyStatus.Paused && PausedFromHere);
    private SpotifyTrack? hidden;
    private long revision;

    public static bool HasRoom(Preferences prefs) => prefs.ShowsSpotifyPlayer && Player.HasRoom(prefs);

    public static bool OwnsSession(string? id) =>
        string.Equals(id, "Spotify.exe", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(id, "Spotify", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(id, "SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify", StringComparison.OrdinalIgnoreCase);

    public long BeginQuery() => ++revision;

    public bool Apply(long request, SpotifyStatus status, SpotifyTrack? track = null)
    {
        if (request != revision || status == SpotifyStatus.Failed) return false;
        AccessDenied = status == SpotifyStatus.Denied;
        switch (status)
        {
            case SpotifyStatus.Playing:
                if (track == null) return false;
                if (hidden != track) hidden = null;
                Track = track;
                PausedFromHere = false;
                State = SpotifyStatus.Playing;
                break;
            case SpotifyStatus.Paused:
                State = SpotifyStatus.Paused;
                break;
            default:
                Reset();
                break;
        }
        return true;
    }

    public bool Command(SpotifyCommand command)
    {
        if (!ShowsRow || AccessDenied) return false;
        if (command == SpotifyCommand.Pause)
        {
            if (State != SpotifyStatus.Playing) return false;
            State = SpotifyStatus.Paused;
            PausedFromHere = true;
        }
        else if (command == SpotifyCommand.Play)
        {
            if (!PausedFromHere) return false;
            State = SpotifyStatus.Playing;
            PausedFromHere = false;
        }
        revision++;
        return true;
    }

    public void Close()
    {
        if (!ShowsRow) return;
        if (State == SpotifyStatus.Playing) hidden = Track;
        else PausedFromHere = false;
        revision++;
    }

    public void Reset()
    {
        revision++;
        State = SpotifyStatus.NotRunning;
        Track = null;
        PausedFromHere = false;
        hidden = null;
    }
}
