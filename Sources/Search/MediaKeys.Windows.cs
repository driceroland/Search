using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Threading;
using Windows.Media;

namespace Search.Windows;

internal sealed partial class App
{
    private WindowsMediaKeys? mediaKeys;

    internal void MediaSoundChanged(TabPage tab, bool playing) =>
        (mediaKeys ??= new WindowsMediaKeys(this)).Heard(tab, playing);

    internal void MediaKeysSettingChanged() => mediaKeys?.Refresh();
    internal void ForgetMediaKeys(TabPage tab) => mediaKeys?.Forget(tab);
}

/// Publish a single Windows transport session for Search. Relinquish that
/// session directly without changing mute, volume or a site's saved settings.
internal sealed class WindowsMediaKeys
{
    private readonly App app;
    private readonly MediaKeysKeeper<TabPage> keeper = new();
    private readonly DispatcherTimer timer = new();
    private SystemMediaTransportControls? controls;
    private TabPage? attached;
    private bool active;

    internal WindowsMediaKeys(App app)
    {
        this.app = app;
        active = app.Windows.Cast<Window>().Any(window => window.IsActive);
        app.Activated += (_, _) => { active = true; Refresh(); };
        app.Deactivated += (_, _) => { active = false; Refresh(); };
        app.Exit += (_, _) => { timer.Stop(); Release(); };
        timer.Tick += (_, _) => Refresh();
    }

    internal void Heard(TabPage page, bool playing)
    {
        keeper.Heard(page, playing, Environment.TickCount64);
        Refresh();
    }

    internal void Forget(TabPage page)
    {
        keeper.Forget(page);
        Refresh();
    }

    internal void Refresh()
    {
        timer.Stop();
        var now = Environment.TickCount64;
        keeper.Refresh(now, active, app.Prefs.KeepsMediaKeys, keeper.Paused?.InPicture == true);
        if (keeper.Deadline is long deadline)
        {
            timer.Interval = TimeSpan.FromMilliseconds(deadline - now);
            timer.Start();
        }
        // The smoke harness drives the same WebView2 command directly, never
        // claiming the test machine's system buttons or contacting other apps.
        if (app.IsTest) return;
        var target = keeper.Target;
        if (target != attached || app.IsExiting) Release();
        if (target == null || app.IsExiting) return;
        try
        {
            if (controls == null)
            {
                var handle = new WindowInteropHelper(target.MediaWindow).Handle;
                if (handle == IntPtr.Zero) return;
                controls = SystemMediaTransportControlsInterop.GetForWindow(handle);
                attached = target;
                controls.ButtonPressed += ButtonPressed;
                var display = controls.DisplayUpdater;
                display.Type = MediaPlaybackType.Music;
                // Do not publish a private title, URL or artwork to the lock screen.
                display.MusicProperties.Title = "Search";
                display.Update();
            }
            controls.IsPlayEnabled = !keeper.Playing;
            controls.IsPauseEnabled = keeper.Playing;
            controls.PlaybackStatus = keeper.Playing ? MediaPlaybackStatus.Playing : MediaPlaybackStatus.Paused;
            controls.IsEnabled = true;
        }
        catch (Exception error) when (Unavailable(error)) { Release(); }
    }

    private static bool Unavailable(Exception error) => error is InvalidOperationException or
        COMException or UnauthorizedAccessException or NotSupportedException or ArgumentException or TypeLoadException;

    private void Release()
    {
        var old = controls;
        controls = null;
        attached = null;
        if (old == null) return;
        try { old.ButtonPressed -= ButtonPressed; }
        catch (Exception error) when (Unavailable(error)) { }
        try
        {
            old.IsEnabled = false;
            old.PlaybackStatus = MediaPlaybackStatus.Closed;
            old.DisplayUpdater.ClearAll();
        }
        catch (Exception error) when (Unavailable(error)) { }
    }

    private void ButtonPressed(SystemMediaTransportControls sender, SystemMediaTransportControlsButtonPressedEventArgs args)
    {
        var button = args.Button;
        if (button is not (SystemMediaTransportControlsButton.Play or SystemMediaTransportControlsButton.Pause)) return;
        var play = button == SystemMediaTransportControlsButton.Play;
        var page = attached;
        app.Dispatcher.BeginInvoke(() =>
        {
            if (page != null && page == attached && sender == controls && play != keeper.Playing)
                _ = page.TransportKey(play);
        });
    }
}

internal sealed partial class TabPage
{
    internal Window MediaWindow => owner;
    private readonly string mediaTransport = "__searchTransport" + Guid.NewGuid().ToString("N");

    // Record only trusted playback. A page may contain several players or reuse
    // one for a playlist. Never start an unplayed, disconnected or replaced track.
    private string WatchMediaKeys() => "\n" + $$"""
        ;(() => {
          const key = '{{mediaTransport}}';
          if (window[key]) return;
          const played = new WeakMap();
          function observe(e) {
            const el = e.target;
            if (!e.isTrusted || !(el instanceof HTMLMediaElement)) return;
            if (e.type === 'emptied' || e.type === 'loadstart' || e.type === 'ended') {
              played.delete(el);
            } else if (e.type === 'playing' || played.has(el)) {
              played.set(el, Math.floor(1000 * (performance.timeOrigin + performance.now())));
            }
          }
          for (const name of ['playing','pause','emptied','loadstart','ended'])
            document.addEventListener(name, observe, true);
          window[key] = (play, expected) => {
            let newest = 0, player;
            for (const el of document.querySelectorAll('audio,video')) {
              if (el.paused !== play || el.muted || !el.volume || el.ended || el.error) continue;
              const time = played.get(el);
              if (time > newest) { newest = time; player = el; }
            }
            if (!expected) return newest;
            if (!player || newest !== expected) return false;
            if (play) player.play().catch(() => {}); else player.pause();
            return true;
          };
        })();
        """;

    internal async Task<bool> TransportKey(bool play)
    {
        if (Core is not { IsSuspended: false } core) return false;
        var navigation = currentNavigationId;
        var command = "window." + mediaTransport + "?.(" + (play ? "true" : "false");
        var frames = new List<Func<string, Task<string>>> { core.ExecuteScriptAsync };
        frames.AddRange(mediaFrames.Select(frame => new Func<string, Task<string>>(frame.ExecuteScriptAsync)));
        // Ask each frame for a timestamp. Only the most recent matching player
        // receives the command, even when both the page and a child contain media.
        var candidates = await Task.WhenAll(frames.Select(async run =>
        {
            var value = await RunMediaScript(run, command + ")");
            // WebView2 can encode a long timestamp in JSON exponent notation.
            return (run, time: long.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out var time) ? time : 0);
        }));
        var best = candidates.MaxBy(pair => pair.time);
        if (best.time <= 0 || disposed || navigation != currentNavigationId) return false;
        return await RunMediaScript(best.run, command + "," + best.time.ToString(CultureInfo.InvariantCulture) + ")") == "true";
    }
}
