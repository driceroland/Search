using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseVideoKeys(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Autoplay, prefs.VideoKeys);
        prefs.Autoplay = AutoplayChoice.Never;
        prefs.VideoKeys = true;
        var window = app.OpenWindow(new WindowSession());
        var host = new Uri(origin).IdnHost;
        var library = window.Library;
        var site = library.Sites.GetValueOrDefault(host);
        var wasAllowed = site?.AllowAutoplay;
        try
        {
            var tab = window.OpenTab(origin + "/media-controls");
            var page = window.GetPage(tab);
            await WaitFor(page, "/media-controls", token);
            Check(!await page.PictureInPicture().WaitAsync(token) && !page.InPicture &&
                !window.Players.Holds.Held(tab.Id), "A page with no video releases its picture-in-picture request.");

            async Task Expect(string expression, string description)
            {
                for (var n = 0; n < 80; n++)
                {
                    if (await page.Execute(expression) == "true") return;
                    await Task.Delay(25, token);
                }
                var details = await page.Execute("[media.paused,media.currentTime,media.duration,document.activeElement?.tagName,window.__searchVideoKeysOff,window.keyStart,window.keyEnd]");
                throw new InvalidOperationException(description + " " + details);
            }

            async Task KeyPress(string key, string code, int keyCode, int modifiers = 0)
            {
                foreach (var type in new[] { "rawKeyDown", "keyUp" })
                {
                    var input = new { type, key, code, windowsVirtualKeyCode = keyCode, modifiers };
                    await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchKeyEvent", JsonSerializer.Serialize(input)).WaitAsync(token);
                }
            }

            // Twenty seconds of unsigned 8-bit PCM silence. A finite local media duration
            // lets the keyboard test check actual seeking without a network or recordings.
            await page.Execute("""
                (() => {
                  const size = 160000, data = new Uint8Array(44 + size), header = new DataView(data.buffer);
                  function bytes(at, text) { for (const c of text) data[at++] = c.charCodeAt(0); }
                  bytes(0, 'RIFF'); header.setUint32(4, 36 + size, true); bytes(8, 'WAVEfmt ');
                  header.setUint32(16, 16, true); header.setUint16(20, 1, true); header.setUint16(22, 1, true);
                  header.setUint32(24, 8000, true); header.setUint32(28, 8000, true);
                  header.setUint16(32, 1, true); header.setUint16(34, 8, true);
                  bytes(36, 'data'); header.setUint32(40, size, true); data.fill(128, 44);
                  const audio = window.media = document.createElement('audio');
                  audio.controls = true; audio.tabIndex = 0; audio.muted = true;
                  audio.src = URL.createObjectURL(new Blob([data], {type:'audio/wav'}));
                  audio.addEventListener('pause', () => window.sawPause = true);
                  document.body.prepend(audio);
                  audio.play().catch(() => {});
                })();
                """);
            await Expect("!!window.sawPause && media.paused && media.duration === 20", "Never Auto-Play stops a muted start.");
            prefs.Autoplay = AutoplayChoice.Muted;
            window.RefreshPreferences();
            await Idle(window, token);
            await page.Execute("media.play().catch(() => {})");
            await Expect("!media.paused", "Stop Media with Sound permits muted media.");

            await page.Execute("""
                media.pause(); media.currentTime = 2; media.focus();
                window.addEventListener('keydown', () => window.keyStart = media.currentTime, true);
                window.addEventListener('keydown', () => window.keyEnd = media.currentTime);
                """);
            await Expect("document.activeElement === media && media.paused && !media.seeking", "A native media element has focus.");
            // WebView2's audio clock can settle slightly past a requested PCM seek.
            // Check the precise delta requested by the handler, then the settled clock.
            await KeyPress("ArrowRight", "ArrowRight", 39);
            await Expect("Math.abs(keyEnd - keyStart - 5) < 0.001 && !media.seeking && Math.abs(media.currentTime - keyEnd) < 0.01",
                "Right skips exactly five seconds.");
            await KeyPress("ArrowLeft", "ArrowLeft", 37);
            await Expect("Math.abs(keyEnd - keyStart + 5) < 0.001 && !media.seeking && Math.abs(media.currentTime - keyEnd) < 0.01",
                "Left seeks back five seconds.");
            await KeyPress(" ", "Space", 32);
            await Expect("!media.paused", "Space starts a focused native player.");
            await KeyPress(" ", "Space", 32);
            await Expect("media.paused", "Space pauses again.");

            await page.Execute("""
                media.currentTime=6;
                media.addEventListener('keydown', e => { e.preventDefault(); media.currentTime=9; }, { once:true });
                """);
            await Expect("!media.seeking", "The previous seek has settled.");
            await KeyPress("ArrowRight", "ArrowRight", 39);
            await Expect("!media.seeking && media.currentTime === 9", "A site that handled the event keeps its controls.");
            await page.Execute("window.originalTime = media.currentTime");
            await page.Execute("""
                window.input = document.createElement('input'); document.body.prepend(input); input.focus()
                """);
            await KeyPress(" ", "Space", 32);
            await KeyPress("ArrowRight", "ArrowRight", 39);
            await Expect("document.activeElement === input && media.paused && media.currentTime === originalTime",
                "Keys in a text field leave the player alone.");

            // Exercise the WebView2 end of Windows media transport on the silent
            // fixture only. Test mode never registers a system transport session.
            Check(!await page.TransportKey(play: true).WaitAsync(token), "Media keys leave site-muted players alone.");
            await page.Execute("media.muted = false; media.play().catch(() => {})");
            await Expect("!media.paused && media.currentTime > originalTime", "The transport fixture is playing.");
            Check(await page.TransportKey(play: false).WaitAsync(token), "Pause reaches the playing element.");
            await Expect("media.paused", "The transport pause takes effect.");
            Check(await page.TransportKey(play: true).WaitAsync(token), "Play reaches the most recent pause.");
            await Expect("!media.paused", "The transport play takes effect.");
            await page.Execute("media.pause(); media.removeAttribute('src'); media.load(); media.dispatchEvent(new Event('playing'))");
            await Expect("media.paused && media.readyState === 0", "Replacing the track clears the media element.");
            Check(!await page.TransportKey(play: true).WaitAsync(token), "A synthetic event cannot claim the play key.");

            prefs.VideoKeys = false;
            window.RefreshPreferences();
            await Expect("window.__searchVideoKeysOff === true", "The switch turns off Search's handler on an open page.");
            prefs.VideoKeys = true;
            window.RefreshPreferences();
            await Expect("window.__searchVideoKeysOff === false", "The switch takes effect immediately on re-enable.");

            window.ExecuteCommand("site");
            await Idle(window, token);
            var allow = VisualChildren(window).OfType<CheckBox>().Single(box =>
                box.IsVisible && AutomationProperties.GetName(box) == "Play Sound by Itself");
            var peer = new CheckBoxAutomationPeer(allow);
            ((IToggleProvider)peer.GetPattern(PatternInterface.Toggle)).Toggle();
            await Idle(window, token);
            Check(library.Sites.GetValueOrDefault(host)?.AllowAutoplay == true,
                "The site card remembers an auto-play exception for the current host.");
        }
        finally
        {
            if (site == null) library.Sites.Remove(host);
            else site.AllowAutoplay = wasAllowed == true;
            (prefs.Autoplay, prefs.VideoKeys) = before;
            window.Close();
        }
    }
}
