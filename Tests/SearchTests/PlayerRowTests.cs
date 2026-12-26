using System.Windows.Automation;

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
            await Idle(window, token);
            Check(ButtonFor("Pause ") == null, "A visible tab has no player row.");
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
            Check(window.Active == music && ButtonFor("Pause ") == null,
                "The player takes you back to its page and removes the row.");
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
}
