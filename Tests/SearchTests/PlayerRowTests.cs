using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePlayerRows(App app, string baseUrl, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.ShowsPlayer, prefs.Sidebar, prefs.Narrowed,
            prefs.ShowsSpotifyPlayer, prefs.SpotifyRowStyle, prefs.SidebarWidth);
        prefs.Layout = TabLayout.Sidebar;
        prefs.ShowsPlayer = true;
        prefs.Sidebar = SidebarState.Full;
        prefs.Narrowed = false;
        var window = app.OpenWindow(new WindowSession());
        try
        {
            var music = window.OpenTab(baseUrl + "/regular");
            var page = window.GetPage(music);
            await WaitFor(page, "/regular", token);
            // Real media elements and transport through WebView2. A silent canvas stream
            // keeps the fixture independent of installed sound devices or protected media.
            await page.Execute("""
                const child = document.createElement('iframe');
                child.srcdoc = '<body></body>';
                child.onload = () => {
                  for (const doc of [document, child.contentDocument]) {
                    const canvas = doc.createElement('canvas');
                    const video = doc.createElement('video');
                    doc.body.append(canvas, video);
                    video.muted = true;
                    video.srcObject = canvas.captureStream(10);
                    video.play();
                    canvas.getContext('2d').fillRect(0,0,10,10);
                  }
                };
                document.body.append(child);
                """);
            async Task WaitForState(bool paused)
            {
                var state = paused ? "true" : "false";
                for (var n = 0; n < 80; n++)
                {
                    if (await page.Execute("""
                        [document, document.querySelector('iframe').contentDocument]
                          .map(doc => doc.querySelector('video').paused)
                        """) == $"[{state},{state}]") return;
                    await Task.Delay(30, token);
                }
                throw new InvalidOperationException($"Both the page and its embedded player should have paused={state}.");
            }

            Button? ButtonFor(string action) => VisualChildren(window).OfType<Button>()
                .FirstOrDefault(button => button.IsVisible && AutomationProperties.GetName(button) == action + music.Label);
            async Task WaitForButton(string action)
            {
                for (var i = 0; i < 80 && ButtonFor(action) == null; i++) await Task.Delay(30, token);
                Check(ButtonFor(action) != null, "Player row should offer " + action + music.Label);
            }

            await WaitForState(false);
            music.PlayingAudio = true; // Supply WebView2's audible-tab notification for the silent stream.
            await WaitForButton("Pause ");
            Check(window.Active == music, "The selected tab has a player row while it plays.");
            var other = window.OpenTab();
            await WaitForButton("Pause ");
            Invoke(window, "Pause " + music.Label);
            await WaitForState(true);
            music.PlayingAudio = false;
            await WaitForButton("Play ");
            Check(window.Active == other, "Pausing a hidden tab leaves the current page alone.");
            Invoke(window, "Play " + music.Label);
            await WaitForState(false);
            music.PlayingAudio = true;
            await WaitForButton("Go to playing tab ");
            Invoke(window, "Go to playing tab " + music.Label);
            await Idle(window, token);
            Check(window.Active == music && ButtonFor("Pause ") != null,
                "The player takes you back to its page and remains available.");
            await ExerciseEmbeddedPlayer(window, page, token);
            // Supply test metadata through the application model. Test windows do not
            // subscribe to or control any real media session on the host computer.
            var spotify = app.Spotify.Player;
            var fixture = new SpotifyTrack("Fixture song", "Fixture artist");
            spotify.Apply(spotify.BeginQuery(), SpotifyStatus.Playing, fixture);
            prefs.ShowsSpotifyPlayer = true;
            prefs.SpotifyRowStyle = SpotifyRowStyle.Thin;
            prefs.SidebarWidth = 250;
            window.RefreshPreferences();
            await Idle(window, token);
            bool Label(string text) => VisualChildren(window).OfType<TextBlock>()
                .Any(item => item.IsVisible && item.Text == text);
            bool Control(string name) => VisualChildren(window).OfType<Button>()
                .Any(button => button.IsVisible && AutomationProperties.GetName(button) == name);
            Check(Label(fixture.Label) && Control("Pause in Spotify") && Control("Next in Spotify") &&
                Control("Previous in Spotify") && Control("Go to Spotify"),
                "The thin Spotify row has a single label with all transport actions.");
            prefs.SpotifyRowStyle = SpotifyRowStyle.AlbumArt;
            spotify.Command(SpotifyCommand.Pause);
            window.RefreshPreferences();
            await Idle(window, token);
            Check(Label(fixture.Title) && Label(fixture.Artist) && Control("Play in Spotify") &&
                Control("Put away Spotify"), "The taller paused row has title, artist, play and dismissal controls.");
            prefs.SidebarWidth = 120;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!Label(fixture.Title) && !Label(fixture.Label) && Control("Play in Spotify"),
                "A narrow sidebar keeps the transport controls without overflowing the title.");
            Invoke(window, "Put away Spotify");
            await Idle(window, token);
            Check(!spotify.ShowsRow, "Dismissing a paused row leaves the player paused.");
        }
        finally
        {
            window.Close();
            app.Spotify.Player.Reset();
            (prefs.Layout, prefs.ShowsPlayer, prefs.Sidebar, prefs.Narrowed,
                prefs.ShowsSpotifyPlayer, prefs.SpotifyRowStyle, prefs.SidebarWidth) = before;
        }
    }

    private static async Task ExerciseEmbeddedPlayer(BrowserWindow window, TabPage page, CancellationToken token)
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        using var stop = CancellationTokenSource.CreateLinkedTokenSource(token);
        var serving = Serve(listener, stop.Token);
        try
        {
            var tab = page.Tab;
            tab.PlayingAudio = false;
            var frame = new TaskCompletionSource<CoreWebView2Frame>();
            var core = page.Core!;
            var address = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/regular";
            void Loaded(object? sender, CoreWebView2FrameCreatedEventArgs args)
            {
                var child = args.Frame;
                child.NavigationCompleted += (_, result) =>
                {
                    if (result.IsSuccess) frame.TrySetResult(child);
                };
            }
            core.FrameCreated += Loaded;
            try
            {
                await page.Execute($$"""
                    document.querySelectorAll('video').forEach(el => el.pause());
                    document.querySelectorAll('iframe,video,canvas').forEach(el => el.remove());
                    const fixture = document.createElement('iframe');
                    fixture.src = {{JsonSerializer.Serialize(address)}};
                    fixture.allow = 'autoplay';
                    document.body.append(fixture);
                    """);
                var embedded = await frame.Task.WaitAsync(TimeSpan.FromSeconds(5), token);
                Check(await page.Execute("document.querySelector('iframe').contentDocument === null") == "true",
                    "The embedded audio runs in a different origin.");
                await embedded.ExecuteScriptAsync("""
                    const samples = new ArrayBuffer(44 + 16000);
                    const wav = new DataView(samples);
                    for (const [at, text] of [[0,'RIFF'],[8,'WAVEfmt '],[36,'data']])
                      for (let i = 0; i < text.length; i++) wav.setUint8(at + i, text.charCodeAt(i));
                    for (const [at, number] of [[4, samples.byteLength - 8], [16, 16], [24,8000], [28,16000], [40,16000]])
                      wav.setUint32(at, number, true);
                    for (const [at, number] of [[20,1],[22,1],[32,2],[34,16]]) wav.setUint16(at, number, true);
                    window.fixtureAudio = new Audio(URL.createObjectURL(new Blob([wav], { type: 'audio/wav' })));
                    fixtureAudio.muted = fixtureAudio.loop = true;
                    window.fixturePlaying = false;
                    fixtureAudio.addEventListener('playing', () => { window.fixturePlaying = true; });
                    fixtureAudio.addEventListener('pause', () => { window.fixturePlaying = false; });
                    const session = navigator.mediaSession;
                    session.metadata = new MediaMetadata({ title: 'Local track', artist: 'Fixture artist' });
                    session.setActionHandler('pause', () => {
                      fixtureAudio.pause();
                      session.playbackState = 'paused';
                    });
                    session.setActionHandler('play', () => {
                      fixtureAudio.play();
                      session.playbackState = 'playing';
                    });
                    session.setActionHandler('nexttrack', () => { session.metadata.title = 'Next local track'; });
                    session.setActionHandler('previoustrack', () => { session.metadata.title = 'Local track'; });
                    fixtureAudio.play().then(() => { session.playbackState = 'playing'; });
                    """);
                Button? Find(string title) => VisualChildren(window).OfType<Button>()
                    .FirstOrDefault(button => button.IsVisible && AutomationProperties.GetName(button) == title);
                async Task Until(Func<Task<bool>> condition, string message)
                {
                    for (var i = 0; i < 100; i++)
                    {
                        if (await condition()) return;
                        await Task.Delay(30, token);
                    }
                    Check(false, message);
                }
                Task Has(string title) => Until(() => Task.FromResult(Find(title) != null), title + " should appear.");
                Task MediaPaused(bool paused) => Until(async () =>
                    // play() clears paused before the playing event reaches the media observer.
                    await embedded.ExecuteScriptAsync(paused
                        ? "fixtureAudio.paused && !window.fixturePlaying"
                        : "!fixtureAudio.paused && window.fixturePlaying") == "true",
                    "The detached audio should follow the sidebar command.");

                await MediaPaused(false);
                tab.PlayingAudio = true;
                const string label = "Local track · Fixture artist";
                const string next = "Next track in " + label;
                await Has(next);
                var control = Find(next);
                await embedded.ExecuteScriptAsync("navigator.mediaSession.metadata.title = 'Local track'");
                await Idle(window, token);
                Check(ReferenceEquals(control, Find(next)), "Unchanged player metadata keeps the existing sidebar control.");
                Invoke(window, next);
                const string nextLabel = "Next local track · Fixture artist";
                await Has("Previous track in " + nextLabel);
                Invoke(window, "Previous track in " + nextLabel);
                await Has("Pause " + label);
                Invoke(window, "Pause " + label);
                await MediaPaused(true);
                tab.PlayingAudio = false;
                await Has("Play " + label);
                Invoke(window, "Play " + label);
                await MediaPaused(false);
                tab.PlayingAudio = true;
                await Has("Pause " + label);
                await embedded.ExecuteScriptAsync("""
                    navigator.mediaSession.setActionHandler('pause', null);
                    navigator.mediaSession.setActionHandler('play', null);
                    navigator.mediaSession.setActionHandler('previoustrack', null);
                    navigator.mediaSession.playbackState = 'none';
                    fixtureAudio.muted = false;
                    """);
                await Until(() => Task.FromResult(Find("Previous track in " + label) == null &&
                    Find("Pause " + label) != null),
                    "Unregistered actions should disappear.");
                Invoke(window, "Pause " + label);
                await MediaPaused(true);
                tab.PlayingAudio = false;
                await Has("Play " + label);
                await page.Execute("document.querySelector('iframe').remove()");
                await Until(() => Task.FromResult(Find("Play " + label) == null),
                    "Removing the paused cross-origin frame should remove its row.");
            }
            finally { core.FrameCreated -= Loaded; }
        }
        finally
        {
            stop.Cancel();
            try { await serving; }
            catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
        }
    }
}
