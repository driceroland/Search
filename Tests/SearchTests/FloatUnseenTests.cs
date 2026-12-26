using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // A silent, finite VP8 movie assembled from the local canvas's own WebP
    // pixels. No remote media, sound device, camera, codec pack or disk file.
    private const string LocalMovie = """
        (() => {
          const canvas = document.createElement('canvas');
          canvas.width = 64; canvas.height = 36;
          const paint = canvas.getContext('2d');
          const frame = color => {
            paint.fillStyle = color; paint.fillRect(0,0,64,36);
            const bytes = atob(canvas.toDataURL('image/webp').split(',')[1]);
            const i = bytes.indexOf('VP8 ');
            if (i < 0) throw new Error('No VP8 encoder');
            return Array.from(bytes.slice(i+8),c => c.charCodeAt(0));
          };
          const first = frame('teal'), second = frame('navy');
          const text = s => Array.from(s,c => c.charCodeAt(0));
          const n = value => [value >> 8 & 255, value & 255];
          const element = (id,...payloads) => {
            const bytes = payloads.flat(), len = bytes.length;
            return [...id.match(/../g).map(x => parseInt(x,16)),0x20,...n(len),...bytes];
          };
          const duration = new ArrayBuffer(8);
          new DataView(duration).setFloat64(0,30000);
          const webm = new Uint8Array([
            ...element('1a45dfa3',element('4282',text('webm')),element('4287',[2]),element('4285',[2])),
            ...element('18538067',
              element('1549a966',element('2ad7b1',[15,66,64]),element('4489',Array.from(new Uint8Array(duration))),
                element('4d80',text('Test')),element('5741',text('Test'))),
              element('1654ae6b',element('ae',element('d7',[1]),element('73c5',[1]),element('83',[1]),
                element('86',text('V_VP8')),element('e0',element('b0',[64]),element('ba',[36])))),
              element('1f43b675',element('e7',[0]),...Array.from({length:60},(_,i) =>
                element('a3',[129,...n(i*500),128],i%2 ? first : second))))
          ]);
          window.testMovie = document.createElement('video');
          testMovie.style.cssText = 'width:480px;height:270px';
          testMovie.src = URL.createObjectURL(new Blob([webm],{type:'video/webm'}));
          testMovie.loop = true;
          testMovie.muted = true;
          window.original = testMovie;
          window.marker = document.createElement('p');
          marker.textContent = 'Text below the video';
          document.body.replaceChildren(testMovie, marker);
          testMovie.play().catch(e => window.playError = String(e));
          return true;
        })()
        """;

    private static async Task ExerciseFloatingVideo(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Use only the local server with a disposable video profile.");
        var prefs = app.Prefs;
        var before = (prefs.FloatsOnLeave, prefs.FloatsAway, prefs.Autoplay, prefs.FloatStyle, prefs.FloatMinimizes,
            prefs.UsesSpaces, prefs.FloatFrame);
        prefs.UsesSpaces = prefs.FloatsOnLeave = prefs.FloatMinimizes = true;
        prefs.FloatsAway = false;
        prefs.Autoplay = AutoplayChoice.All;
        prefs.FloatStyle = FloatStyle.Search;
        var video = new Tab { Url = origin + "/float-video" };
        var other = new Tab { Url = origin + "/float-other" };
        var first = new Workspace { Tabs = [video, other], ActiveId = video.Id };
        var second = new Workspace();
        var window = app.OpenWindow(new WindowSession { SpaceId = first.Id, Spaces = [first, second] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var page = window.GetPage(video);
        var library = window.Library;
        var host = new Uri(origin).IdnHost;
        var site = library.Sites.GetValueOrDefault(host);
        var grounded = site?.NoFloat == true;
        async Task Wait(Func<bool> done, string why)
        {
            for (var n = 0; n < 180; n++)
            {
                if (done()) return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException(why + " " + await Details());
        }
        Task<string?> Details() => page.Execute("""
            [testMovie.paused,testMovie.ended,testMovie.readyState,testMovie.error?.message,window.playError,
              testMovie.videoWidth,testMovie.duration,testMovie.currentTime,testMovie.muted,document.visibilityState,
              testMovie.hasAttribute('data-office-float'),testMovie.getBoundingClientRect().width,location.pathname]
            """);
        async Task AssertPage(string expression, string why)
        {
            for (var n = 0; n < 120; n++)
            {
                if (await page.Execute(expression) == "true") return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException(why + " " + await Details());
        }
        async Task Stays(string why)
        {
            await Idle(window, token);
            await Wait(() => !window.CheckingForVideo, why);
            Check(window.FloatingVideoWindow == null && !page.InPicture, why);
        }
        async Task ComesOut()
        {
            await Wait(() => window.FloatingVideoWindow != null && page.InPicture && !window.CheckingForVideo,
                $"Expected this video to float. Seen={page.VideoSeen}, possible={page.MayHaveVideo}.");
            await AssertPage("original===testMovie && testMovie.hasAttribute('data-office-float') && " +
                "getComputedStyle(marker).visibility==='hidden' && getComputedStyle(testMovie).visibility==='visible' && !testMovie.paused",
                "The same player is visible while other page content is hidden.");
        }
        async Task WentBack()
        {
            await Wait(() => window.FloatingVideoWindow == null && !page.InPicture, "The video must return to the tab.");
            await AssertPage("original===testMovie && !testMovie.hasAttribute('data-office-float') && " +
                "getComputedStyle(marker).visibility==='visible' && testMovie.style.width==='480px'",
                "The same page and its layout are restored.");
        }
        void Press(string title)
        {
            var button = VisualChildren(window.FloatingVideoWindow!).OfType<Button>().Single(candidate =>
                AutomationProperties.GetName(candidate) == title);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }

        try
        {
            await WaitFor(page, "/float-video", token);
            var controller = page.Core;
            library.Site(new Uri(origin)).NoFloat = false;
            Check(await page.Execute(LocalMovie) == "true", "The local video fixture was built.");
            await AssertPage("!testMovie.paused && testMovie.videoWidth===64 && testMovie.duration===30",
                "A silent 30-second local video is playing.");
            await Wait(() => page.VideoSeen, "The observer saw the real playback event.");
            window.Select(other, focus: false);
            await Stays("A never-heard background loop stays on its page.");
            window.Select(video, focus: false);
            await page.Execute("testMovie.muted=false;testMovie.play();true");
            await AssertPage("!testMovie.muted && !testMovie.paused", "The live video is unmuted.");
            await page.Execute("testMovie.muted=true;testMovie.className='video-preview';true");
            window.Select(other, focus: false);
            await Stays("A thumbnail preview is not the main video.");
            window.Select(video, focus: false);
            await page.Execute("testMovie.className='';testMovie.pause();true");
            window.Select(other, focus: false);
            await Stays("A video paused by hand stays put.");
            window.Select(video, focus: false);
            await page.Execute("testMovie.play();true");
            await AssertPage("!testMovie.paused && testMovie.readyState>=2", "The video resumed.");
            await page.Execute("testMovie.disablePictureInPicture=true;true");
            Check(!await page.PictureInPicture().WaitAsync(token) && window.FloatingVideoWindow == null,
                "A site's disabled player cannot be forced out.");
            await page.Execute("testMovie.disablePictureInPicture=false;true");
            window.Select(other, focus: false);
            await ComesOut();
            var panel = window.FloatingVideoWindow!;
            Check(!panel.ShowActivated && !panel.ShowInTaskbar && !panel.Topmost && panel.Left < -10000,
                "The disposable panel never covers or activates over the user's applications.");
            Check(window.Active == other && page.Core == controller && !window.Players.Holds.Held(video.Id),
                "Moving the live surface leaves focus and the WebView2 controller intact.");
            await window.RefreshMovie();
            Press("Pause");
            await AssertPage("testMovie.paused", "The native control pauses the live player.");
            Press("Forward 15 seconds");
            await AssertPage("testMovie.currentTime>=15", "The native control seeks forward.");
            Press("Back 15 seconds");
            await AssertPage("testMovie.currentTime<15", "The native control seeks back.");
            await window.RefreshMovie();
            Press("Play");
            await AssertPage("!testMovie.paused", "The native control resumes the same video.");
            var width = panel.Width;
            Press("Minimize the floating video");
            Check(panel.Width == 220, "Minimize makes a compact video.");
            Press("Restore the floating video");
            Check(panel.Width == width, "Restore uses the original size.");
            Press("Back to tab");
            await WentBack();
            Check(window.Active == video, "Back to tab selects the source.");
            window.ChangeSpace(second);
            await ComesOut();
            Press("Back to tab");
            await WentBack();
            Check(window.Active == video, "The return button also restores the original space.");

            library.Site(new Uri(origin)).NoFloat = true;
            window.Select(other, focus: false);
            await Stays("The per-site switch keeps the video on its page.");
            window.Select(video, focus: false);
            Check(window.RunShortcut(Key.P, ModifierKeys.Control | ModifierKeys.Shift), "Ctrl+Shift+P floats on request.");
            await ComesOut();
            Press("Close floating video");
            await WentBack();
            library.Site(new Uri(origin)).NoFloat = false;
            prefs.FloatsOnLeave = false;
            window.Select(other, focus: false);
            await Stays("The general switch disables automatic floating.");
            window.Select(video, focus: false);
            prefs.FloatsOnLeave = true;
            window.Select(other, focus: false);
            window.Select(video, focus: false);
            await Idle(window, token);
            await WentBack();
            Check(page.Core == controller && prefs.FloatFrame == before.FloatFrame,
                "A quick return cannot strand a video or save test window placement.");

            first.Splits.Add([video.Id, other.Id]);
            window.RefreshPreferences();
            window.Select(other, focus: false);
            await Stays("The other visible pane of a split does not leave the screen.");
            window.ChangeSpace(second);
            await ComesOut();
            window.ChangeSpace(first);
            await WentBack();
            Check(window.Active == other, "Returning to a split does not take focus from the other pane.");
            first.Splits.Clear();
            window.Select(video, focus: false);
            await Idle(window, token);

            // Same-origin embedded players retain the very same document,
            // including the iframe's original dimensions and control state.
            await page.Execute("""
                (() => {
                  testMovie.pause();
                  window.embedded = document.createElement('iframe');
                  embedded.style.cssText = 'width:510px;height:300px';
                  document.body.append(embedded);
                  const nested = embedded.contentDocument.createElement('video');
                  nested.style.cssText = testMovie.style.cssText;
                  nested.src = testMovie.src;
                  nested.loop = true;
                  nested.muted = true;
                  embedded.contentDocument.body.append(nested);
                  window.frameMovie = nested;
                  nested.play();
                  return true;
                })()
                """);
            await AssertPage("frameMovie.readyState>=2 && !frameMovie.paused", "The iframe is playing.");
            Check(await page.PictureInPicture().WaitAsync(token), "A playing same-origin iframe can float.");
            await Wait(() => window.FloatingVideoWindow != null, "The frame is visible in the panel.");
            await AssertPage("embedded.hasAttribute('data-office-float') && frameMovie.hasAttribute('data-office-float')",
                "Only the frame and the movie in it are lifted.");
            Check(await page.PictureInPicture().WaitAsync(token), "The shortcut returns the frame.");
            await AssertPage("!embedded.hasAttribute('data-office-float') && !frameMovie.hasAttribute('data-office-float') && " +
                "embedded.style.width==='510px' && !frameMovie.paused", "The active iframe is restored.");
            await page.Execute("embedded.remove();testMovie.play();true");
            await AssertPage("!testMovie.paused && testMovie.readyState>=2", "Playback is back in the main document.");
            prefs.FloatsAway = true;
            window.WindowState = WindowState.Minimized;
            await ComesOut();
            window.Hide();
            await WentBack();
            Check(window.FloatingVideoWindow == null, "Explicitly hiding Search also dismisses the floating video.");
        }
        finally
        {
            if (site == null) library.Sites.Remove(host);
            else site.NoFloat = grounded;
            window.CloseRequested();
            (prefs.FloatsOnLeave, prefs.FloatsAway, prefs.Autoplay, prefs.FloatStyle, prefs.FloatMinimizes,
                prefs.UsesSpaces, prefs.FloatFrame) = before;
        }
    }
}
