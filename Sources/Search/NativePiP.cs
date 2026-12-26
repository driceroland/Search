using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    internal bool InPicture => owner.Players.IsPictured(Tab.Id) || owner.Players.Holds.Held(Tab.Id);
    internal bool VideoSeen { get; private set; }
    internal bool MayHaveVideo => VideoSeen || noisy;

    private string PictureEvents() => "\n" + $$"""
        ;(() => {
          function plays(e) {
            if (!e.isTrusted || !(e.target instanceof HTMLVideoElement)) return;
            window.chrome.webview.postMessage("video-{{channel}}");
            document.removeEventListener('playing', plays, true);
          }
          document.addEventListener('playing', plays, true);
          window.addEventListener('pageshow', e => {
            if (e.persisted && document.querySelector('video')) window.chrome.webview.postMessage("video-{{channel}}");
          });
          if (window !== window.top) return;
          const picture = e => {
            if (e.isTrusted) window.chrome.webview.postMessage({channel:'{{channel}}', kind:'picture',
              value:e.type === 'enterpictureinpicture' ? 'entered' : 'left'});
          };
          document.addEventListener('enterpictureinpicture', picture, true);
          document.addEventListener('leavepictureinpicture', picture, true);
        })();
        """;

    internal Task<bool> PictureInPicture() => owner.ToggleFloatingVideo(this);

    private const string FloatWorld = "Search.FloatingVideo";

    private async Task InstallFloatObserver(CoreWebView2 core)
    {
        var played = JsonSerializer.Serialize("video-" + channel);
        void Played(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            if (!disposed && !VideoSeen && e.WebMessageAsJson == played) VideoSeen = true;
        }
        void Frame(object? sender, CoreWebView2FrameCreatedEventArgs args)
        {
            try
            {
                args.Frame.WebMessageReceived += Played;
                args.Frame.FrameCreated += Frame;
            }
            catch (Exception error) when (VideoError(error) || error is NotImplementedException) { }
        }
        core.WebMessageReceived += Played;
        core.FrameCreated += Frame;
        core.SourceChanged += (_, e) => { if (e.IsNewDocument) VideoSeen = false; };
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Page.addScriptToEvaluateOnNewDocument",
                JsonSerializer.Serialize(new { worldName = FloatWorld, source = FloatWatch }));
        }
        catch (Exception error) when (VideoError(error)) { }
    }

    private static bool VideoError(Exception error) => error is InvalidOperationException or COMException or
        TimeoutException or OperationCanceledException or KeyNotFoundException or JsonException or ArgumentException;

    // Media elements stay in their original frame. Only a fixed set of playback
    // commands and booleans cross into the host. A site cannot open a panel
    // using a web message or substitute a command handler in its own world.
    internal sealed class Movie(TabPage page, CoreWebView2 core, ulong navigation, string source)
    {
        private readonly string id = Guid.NewGuid().ToString("N");
        private int context;
        internal TabPage Page => page;
        internal bool Current => !page.disposed && page.Core == core && navigation == page.currentNavigationId &&
            string.Equals(source, core.Source, StringComparison.Ordinal);
        internal bool Native { get; private set; }
        internal bool Meeting { get; private set; }
        internal bool EndedNative { get; private set; }
        internal bool Playing { get; private set; }
        internal bool SkipAd { get; private set; }
        internal double Progress { get; private set; }
        internal bool Available { get; private set; }
        internal bool HasPicture { get; private set; }

        private async Task<JsonDocument> Call(string method, object parameters) =>
            JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync(method, JsonSerializer.Serialize(parameters))
                .WaitAsync(TimeSpan.FromSeconds(3)));

        private async Task<JsonElement> Run(string expression, bool gesture = false)
        {
            if (page.Core != core || context == 0) return default;
            using var reply = await Call("Runtime.evaluate", new
            {
                contextId = context, expression, awaitPromise = true, returnByValue = true, userGesture = gesture
            });
            return reply.RootElement.GetProperty("result").TryGetProperty("value", out var value) ? value.Clone() : default;
        }

        internal async Task<bool> Find(bool automatic, bool system, bool meeting)
        {
            using var tree = await Call("Page.getFrameTree", new { });
            if (!Current) return false;
            static IEnumerable<string> Frames(JsonElement tree)
            {
                if (tree.GetProperty("frame").GetProperty("id").GetString() is { } id) yield return id;
                if (!tree.TryGetProperty("childFrames", out var children)) yield break;
                foreach (var child in children.EnumerateArray())
                    foreach (var frame in Frames(child)) yield return frame;
            }
            // First try the top document. Only descend into embedded players
            // when the main document did not have a video to offer.
            var frames = Frames(tree.RootElement.GetProperty("frameTree")).Take(meeting ? 1 : 32);
            foreach (var frameId in frames)
            {
                if (!Current) break;
                try
                {
                    using var world = await Call("Page.createIsolatedWorld", new { frameId, worldName = FloatWorld });
                    if (!Current) break;
                    context = world.RootElement.GetProperty("executionContextId").GetInt32();
                    var flags = JsonSerializer.Serialize(new { automatic, system, meeting, id });
                    var result = await Run(FloatWatch + FloatObserver + "\nwindow.__searchFloat.find(" + flags + ")",
                        !automatic && system);
                    if (result.ValueKind != JsonValueKind.String) continue;
                    switch (result.GetString())
                    {
                        case "exit": EndedNative = true; return true;
                        case "native": Native = true; return true;
                        case "meeting": Meeting = true; return true;
                        case "video": return true;
                    }
                }
                catch (Exception error) when (VideoError(error)) { }
            }
            return false;
        }

        internal async Task Refresh(string command = "")
        {
            if (!Current) { Available = false; return; }
            try
            {
                var skip = page.app.Prefs.FloatYouTubeSkipAd;
                var args = JsonSerializer.Serialize(new { command, skip, id });
                var state = await Run("window.__searchFloat?.state(" + args + ")", command == "playPause");
                Available = state.ValueKind == JsonValueKind.Object && state.GetProperty("available").GetBoolean();
                if (!Available) return;
                HasPicture = Meeting || state.GetProperty("picture").GetBoolean();
                Playing = state.GetProperty("playing").GetBoolean();
                SkipAd = state.GetProperty("skip").GetBoolean();
                Progress = state.GetProperty("progress").GetDouble();
            }
            catch (Exception error) when (VideoError(error)) { Available = false; }
        }

        internal async Task Return()
        {
            try { await Run("window.__searchFloat?.land('" + id + "')"); }
            catch (Exception error) when (VideoError(error)) { }
        }
    }

    internal async Task<Movie?> LiftMovie(bool automatic, bool system, bool meeting)
    {
        if (disposed || IsPeek || Loading || Core is not { IsSuspended: false, ContainsFullScreenElement: false } core ||
            owner.PageFillsScreen(this) || control.Parent != container) return null;
        var movie = new Movie(this, core, currentNavigationId, core.Source);
        try { return await movie.Find(automatic, system, meeting) ? movie : null; }
        catch (Exception error) when (VideoError(error)) { return null; }
    }

    private FrameworkElement? floatingPlaceholder;

    internal void PresentMovie(Grid layer, bool meeting, Action back)
    {
        container.Children.Remove(control);
        layer.Children.Insert(0, control);
        control.IsHitTestVisible = control.Focusable = meeting;
        control.Visibility = Visibility.Visible;
        var button = Design.Button("Return video to tab", "Return video to tab", back, "Tile");
        button.HorizontalAlignment = HorizontalAlignment.Center;
        button.VerticalAlignment = VerticalAlignment.Center;
        floatingPlaceholder = button;
        container.Children.Add(button);
    }

    internal void ReturnMovie(Grid layer)
    {
        layer.Children.Remove(control);
        if (floatingPlaceholder != null) container.Children.Remove(floatingPlaceholder);
        floatingPlaceholder = null;
        if (disposed) return;
        control.IsHitTestVisible = control.Focusable = true;
        if (control.Parent == null) container.Children.Insert(0, control);
        control.Visibility = visible ? Visibility.Visible : Visibility.Hidden;
    }

    // Install in a DevTools isolated world in each frame. Media and styles
    // are never copied between origins. Restoring drops only our sheets and
    // markers, preserving site handlers, scroll position and inline styles.
    private const string FloatWatch = """
        (() => {
          if (window.__searchWatched) return;
          const heard = new WeakSet(), unseen = new WeakSet();
          const watch = e => {
            const v = e.target;
            if (!e.isTrusted || !(v instanceof HTMLVideoElement)) return;
            if (e.type === 'emptied') { heard.delete(v); unseen.delete(v); return; }
            if (v.paused) {
              if (e.type === 'pause' && document.hidden) unseen.add(v);
              return;
            }
            unseen.delete(v);
            if (!v.muted && v.volume > 0) heard.add(v);
          };
          for (const name of ['playing','play','volumechange','pause','emptied'])
            document.addEventListener(name,watch,true);
          window.__searchWatched = {heard,unseen};
        })();
        """;

    private const string FloatObserver = """
        (() => {
          if (window.__searchFloat) return;
          const {heard,unseen} = window.__searchWatched;
          let video, native, meeting, missing, reason, active, rollback = [];
          function real(v) {
            if (v.srcObject instanceof MediaStream || (!heard.has(v) && (v.muted || !v.volume))) return false;
            if (Number.isFinite(v.duration) && v.duration > 0 && v.duration < 10) return false;
            const r = v.getBoundingClientRect();
            if (r.width * r.height < 320 * 180) return false;
            for (let p = v; p && p !== document.body; p = p.parentElement) {
              if (p.matches('a[href]')) return false;
              const s = [p.tagName,p.id,p.className].join(' ');
              if (/(^|[\s_-])(preview|thumbnail)(?=$|[\s_-])/i.test(s) ||
                  /(^|[\s_-])(preview|thumbnail)[A-Z]/.test(s)) return false;
            }
            return true;
          }
          function candidate(automatic, paused = false) {
            if (document.featurePolicy?.allowsFeature('picture-in-picture') === false) return;
            let best, area = 0;
            for (const v of document.querySelectorAll('video')) {
              if (v.disablePictureInPicture || v.ended || v.error || v.readyState < 2 ||
                  !paused && v.paused && !(document.hidden && unseen.has(v)) || !v.videoWidth || !v.videoHeight) continue;
              const rect = v.getBoundingClientRect(), size = rect.width * rect.height;
              if (size <= area || automatic && !real(v)) continue;
              const style = getComputedStyle(v);
              if (style.visibility !== 'visible' || style.opacity === '0') continue;
              best = v;
              area = size;
            }
            return best;
          }
          function inCall() {
            return window === window.top && location.origin === 'https://meet.google.com' &&
              !!document.querySelector('[data-participant-id], [data-is-muted], [data-requested-participant-id]') &&
              Array.from(document.querySelectorAll('video')).some(v =>
                v.srcObject instanceof MediaStream && v.srcObject.active);
          }
          function isolate(item) {
            const doc = item.ownerDocument;
            const sheet = new doc.defaultView.CSSStyleSheet();
            sheet.replaceSync(
              'html,body{background:black!important;overflow:hidden!important}' +
              'html,body,body *{visibility:hidden!important}' +
              'html,body,[data-office-player-parent]{transform:none!important;contain:none!important;' +
                'filter:none!important;perspective:none!important;overflow:visible!important;' +
                'clip-path:none!important;will-change:auto!important;content-visibility:visible!important}' +
              'html,body{overflow:hidden!important}' +
              '[data-office-float]{visibility:visible!important;position:fixed!important;inset:0!important;' +
                'width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;' +
                'min-width:0!important;min-height:0!important;border:none!important;margin:0!important;' +
                'padding:0!important;object-fit:contain!important;transform:none!important;' +
                'opacity:1!important;z-index:2147483647!important;background:black!important}');
            const tag = (el,key) => {
              if (el.hasAttribute(key)) return;
              el.setAttribute(key,'');
              rollback.push(() => el.removeAttribute(key));
            };
            tag(item,'data-office-float');
            for (let p = item.parentElement; p && p !== doc.body; p = p.parentElement) tag(p,'data-office-player-parent');
            doc.adoptedStyleSheets = [...doc.adoptedStyleSheets,sheet];
            rollback.push(() => { doc.adoptedStyleSheets = doc.adoptedStyleSheets.filter(s => s !== sheet); });
          }
          function clear() {
            for (const restore of rollback.reverse()) try { restore(); } catch {}
            rollback = [];
          }
          function alone(v) {
            try {
              let w = window;
              const chain = [v];
              while (w !== w.top) {
                if (!w.frameElement) return false;
                chain.push(w.frameElement);
                w = w.parent;
              }
              for (const item of chain) isolate(item);
              return true;
            } catch { clear(); return false; }
          }
          function land(id) {
            if (active !== id) return;
            clear();
            if (native && document.pictureInPictureElement === video)
              document.exitPictureInPicture().catch(() => {});
            active = video = native = meeting = reason = null;
          }
          async function find(options) {
            if (document.fullscreenElement || window.documentPictureInPicture?.window) return;
            if (active) land(active);
            active = options.id;
            if (document.pictureInPictureElement) {
              if (options.automatic) return;
              await document.exitPictureInPicture();
              return 'exit';
            }
            if (options.meeting && inCall()) { meeting = true; return 'meeting'; }
            if (options.meeting && options.automatic) return;
            const v = candidate(options.automatic) || (!options.automatic && options.system && candidate(false,true));
            if (!v) return;
            if (options.system && document.pictureInPictureEnabled) {
              try {
                await v.requestPictureInPicture();
                if (active !== options.id) return;
                if (document.pictureInPictureElement === v) {
                  video = v; native = true; return 'native';
                }
              } catch {}
            }
            // WebView2 may require a fresh page gesture for native PiP. Do
            // not synthesise one for a tab switch. Use the existing surface.
            if (active === options.id && alone(v)) { video = v; return 'video'; }
          }
          function skipButton() {
            if (location.protocol !== 'https:' ||
                !['www.youtube.com','youtube.com','m.youtube.com','music.youtube.com'].includes(location.hostname)) return;
            const player = video?.closest('.html5-video-player.ad-showing');
            if (!player) return;
            for (const button of player.querySelectorAll('button.ytp-skip-ad-button, button.ytp-ad-skip-button-modern, button.ytp-ad-skip-button')) {
              if (button.closest('[hidden],[inert],[aria-hidden=true],[aria-disabled=true],:disabled') ||
                  !button.offsetWidth || !button.offsetHeight || getComputedStyle(button).pointerEvents === 'none') continue;
              let hidden = false;
              for (let node = button; node && node !== player; node = node.parentElement)
                if (getComputedStyle(node).opacity === '0' || node.style.visibility === 'hidden') hidden = true;
              if (!hidden) return button;
            }
          }
          function state({command,skip,id}) {
            if (id !== active) return;
            if (meeting) return {available:inCall(),playing:true,skip:false,progress:0};
            if (!video || native && document.pictureInPictureElement !== video) return;
            let cause = !video.isConnected || video.error || !video.readyState ||
              !video.getClientRects().length ? 'gone' : video.ended ? 'ended' : null;
            if (cause && !native) {
              clear();
              const next = candidate(true);
              if (next && next !== video && alone(next)) { video = next; cause = null; }
              else if (video.isConnected) alone(video);
            }
            if (cause !== reason) { reason = cause; missing = performance.now(); }
            if (cause && performance.now() - missing >= (cause === 'ended' ? 10000 : 1000)) return;
            if (command === 'playPause') {
              if (video.paused) video.play().catch(() => {});
              else video.pause();
            }
            if ((command === 'back' || command === 'forward') && Number.isFinite(video.duration))
              video.currentTime = Math.max(0,Math.min(video.duration,video.currentTime+(command === 'back' ? -15 : 15)));
            const button = skip && !native && skipButton();
            if (button && command === 'skip') button.click();
            return {available:true,picture:cause !== 'gone',playing:!video.paused,skip:!!button,
              progress:Number.isFinite(video.duration) && video.duration > 0 ? video.currentTime / video.duration : 0};
          }
          addEventListener('pagehide',() => land(active),true);
          window.__searchFloat = {find,land,state};
        })();
        """;
}
