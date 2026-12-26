using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Windows.Media.Control;
using Windows.Storage.Streams;
using Session = Windows.Media.Control.GlobalSystemMediaTransportControlsSession;
using SessionManager = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager;
using Playback = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionPlaybackStatus;

namespace Search.Windows;

internal sealed partial class App
{
    internal SpotifyWindows Spotify { get; } = new();
}

/// One monitor per app, shared by every regular window with a visible player.
/// Read artwork from the Windows media session without a web request or account.
internal sealed class SpotifyWindows
{
    private readonly DispatcherTimer timer = new() { Interval = SpotifyPlayer.Interval };
    private readonly List<WatchToken> watchers = [];
    private SessionManager? manager;
    private Session? session;
    private bool querying;
    private bool sending;
    private SpotifyTrack? artworkTrack;
    internal BitmapSource? Cover { get; private set; }
    internal SpotifyPlayer Player { get; } = new();

    internal SpotifyWindows() => timer.Tick += async (_, _) => await Refresh();

    private sealed class WatchToken(SpotifyWindows owner, Action changed, bool artwork) : IDisposable
    {
        internal Action Changed => changed;
        internal bool Artwork => artwork;
        public void Dispose() => owner.Remove(this);
    }

    internal IDisposable Watch(Action changed, bool artwork)
    {
        var token = new WatchToken(this, changed, artwork);
        watchers.Add(token);
        if (!timer.IsEnabled)
        {
            timer.Start();
            _ = Refresh();
        }
        return token;
    }

    private void Remove(WatchToken token)
    {
        watchers.Remove(token);
        if (watchers.Count != 0) return;
        // A redraw can detach and reattach a window's row in the same layout pass.
        Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.ContextIdle, () =>
        {
            if (watchers.Count != 0) return;
            timer.Stop();
            session = null;
            manager = null;
            Cover = null;
            artworkTrack = null;
            Player.Reset();
        });
    }

    private void Notify()
    {
        foreach (var token in watchers.ToArray()) token.Changed();
    }

    private async Task Refresh()
    {
        if (watchers.Count == 0 || querying || sending) return;
        querying = true;
        var request = Player.BeginQuery();
        var previous = (Player.ShowsRow, Player.PausedFromHere, Player.Track, Cover);
        try
        {
            var service = manager ?? await SessionManager.RequestAsync();
            if (watchers.Count == 0) return;
            manager = service;
            Session? target = null;
            Playback? status = null;
            foreach (var candidate in service.GetSessions())
            {
                if (!SpotifyPlayer.OwnsSession(candidate.SourceAppUserModelId)) continue;
                var state = candidate.GetPlaybackInfo()?.PlaybackStatus;
                if (target != null && state != Playback.Playing) continue;
                target = candidate;
                status = state;
                if (status == Playback.Playing) break;
            }
            if (target == null)
            {
                if (Player.Apply(request, SpotifyStatus.NotRunning)) session = null;
            }
            else if (status == Playback.Playing)
            {
                var info = await target.TryGetMediaPropertiesAsync();
                if (info == null || watchers.Count == 0) return;
                var track = new SpotifyTrack(SafeTitle(info.Title), SafeTitle(info.Artist));
                if (track.Title.Length == 0 || !Player.Apply(request, SpotifyStatus.Playing, track)) return;
                session = target;
                if (track != artworkTrack)
                {
                    Cover = null;
                    artworkTrack = null;
                }
                if (track != artworkTrack && Player.ShowsRow && watchers.Any(watcher => watcher.Artwork))
                {
                    var image = await ReadCover(info.Thumbnail);
                    if (Player.Track == track && watchers.Any(watcher => watcher.Artwork))
                    {
                        artworkTrack = track;
                        Cover = image;
                    }
                }
            }
            else if (status is Playback.Paused or Playback.Stopped or Playback.Closed)
            {
                if (Player.Apply(request, status == Playback.Paused ? SpotifyStatus.Paused : SpotifyStatus.Stopped))
                    session = target;
            }
        }
        catch (UnauthorizedAccessException)
        {
            if (Player.Apply(request, SpotifyStatus.Denied)) session = null;
            manager = null;
        }
        catch (Exception error) when (Unavailable(error))
        {
            // A restarting media service should not flash the row on and off.
            manager = null;
        }
        finally
        {
            querying = false;
            if (Player.Track == null || !watchers.Any(watcher => watcher.Artwork))
            {
                artworkTrack = null;
                Cover = null;
            }
            if (previous != (Player.ShowsRow, Player.PausedFromHere, Player.Track, Cover)) Notify();
        }
    }

    private static string SafeTitle(string value) =>
        Address.Clean(value.Length > 1024 ? value[..1024] : value).Trim();

    private static bool Unavailable(Exception error) => error is InvalidOperationException or ArgumentException or
        COMException or IOException or NotSupportedException or OperationCanceledException or NotImplementedException;

    private static async Task<BitmapSource?> ReadCover(IRandomAccessStreamReference? source)
    {
        if (source == null) return null;
        try
        {
            using var stream = await source.OpenReadAsync();
            if (stream.Size is 0 or > 4194304) return null;
            using var input = stream.AsStreamForRead();
            var cover = new BitmapImage();
            cover.BeginInit();
            cover.StreamSource = input;
            cover.DecodePixelWidth = 96;
            cover.CacheOption = BitmapCacheOption.OnLoad;
            cover.EndInit();
            cover.Freeze();
            return cover;
        }
        catch (Exception error) when (Unavailable(error) || error is UnauthorizedAccessException or FormatException)
        {
            return null;
        }
    }

    internal async Task Send(SpotifyCommand command)
    {
        if (watchers.Count == 0 || sending || session is not { } target || !Player.Command(command)) return;
        sending = true;
        Notify();
        try
        {
            var accepted = command switch
            {
                SpotifyCommand.Previous => await target.TrySkipPreviousAsync(),
                SpotifyCommand.Next => await target.TrySkipNextAsync(),
                SpotifyCommand.Pause => await target.TryPauseAsync(),
                SpotifyCommand.Play => await target.TryPlayAsync(),
                _ => false
            };
            if (accepted) await Task.Delay(350);
        }
        catch (Exception error) when (Unavailable(error) || error is UnauthorizedAccessException) { }
        finally { sending = false; }
        await Refresh();
    }

    internal void Hide()
    {
        Player.Close();
        Notify();
    }

    internal bool Activate()
    {
        if (!Player.ShowsRow || session == null || watchers.Count == 0) return false;
        // Only foreground an existing desktop window. Never invoke a URI to launch Spotify.
        var processes = Process.GetProcessesByName("Spotify");
        try
        {
            foreach (var process in processes)
            {
                try
                {
                    var handle = process.MainWindowHandle;
                    if (handle == IntPtr.Zero) continue;
                    if (IsIconic(handle)) ShowWindowAsync(handle, 9);
                    if (SetForegroundWindow(handle)) return true;
                }
                catch (Exception error) when (error is InvalidOperationException or System.ComponentModel.Win32Exception) { }
            }
        }
        finally { foreach (var process in processes) process.Dispose(); }
        return false;
    }

    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] private static extern bool ShowWindowAsync(IntPtr window, int command);
}
