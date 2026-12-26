// Generated from Sources/Search/Float.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Float
{
    private NSPanel? panel;

    private Controls? controls;

    public Action? onClose;

    public Action? onReturn;

    public Action<Action<bool>>? onPlayPause;

    public Action<double>? onSkip;

    public Action? onSkipAd;

    public Action<Action<double, bool, bool>>? onProgress;

    public Action<Action<bool>>? onGone;

    private Timer? ticker;

    public bool showing
    {
        get
        {
            return (panel != null);
        }
    }

    private NSView? cover;

    public bool covered
    {
        get
        {
            return (cover != null);
        }
    }

    public bool coveredByStill
    {
        get
        {
            return (cover?.layer?.contents != null);
        }
    }

    public static NSPoint? benchAway;

    public static bool flicks = false;

    public static bool minimizes = false;

    public void benchTuck()
    {
        controls?.benchMinimize();
    }

    public enum ResizeHandle
    {
        topLeft,
        topRight,
        bottomLeft,
        bottomRight,
        left,
        right,
        top,
        bottom,
    }

    public static List<NSRect>? benchScreens;

    private List<NSObjectProtocol> keeping = new List<NSObjectProtocol> {  };

    private void uncover()
    {
        if (!((cover is { } __swiftOptional5)))
        {
            return;
        }
        this.cover = null;
        NSAnimationContext.runAnimationGroup((context) => { context.duration = Motion.seconds(0.12); __swiftOptional5.animator().alphaValue = 0; }, completionHandler: () => __swiftOptional5.removeFromSuperview());
    }

    private sealed class Controls : NSView
    {
        public Action? onClose;

        public Action? onReturn;

        public Action? onPlayPause;

        public Action<double>? onSkip;

        public Action? onSkipAd;

        public Action? onEnter;

        public bool playing = true;

        public double progress = 0;

        public bool canSkipAd = false;

        private bool near = false;

        public bool isNear
        {
            get
            {
                return near;
            }
        }

        private List<NSButton> buttons
        {
            get
            {
                return new[] { close, tuck, back, rewind, pause, forward, skipAd };
            }
        }

        private void fade(double to)
        {
            near = (to > 0);
            NSAnimationContext.runAnimationGroup((context) => { context.duration = Motion.seconds(0.16); buttons.forEach((__swiftArg9_0) => { __swiftArg9_0.animator().alphaValue = to; }); line.animator().alphaValue = to; });
            CATransaction.begin();
            CATransaction.setAnimationDuration(Motion.seconds(0.16));
            scrim.opacity = new Swift.Float(to);
            CATransaction.commit();
        }

        private ResizeHandle? resizing;

        private List<(NSRect screen, NSRect area)> rooms = new List<(NSRect screen, NSRect area)> {  };

        private NSPoint? keptAt;

        private void handOver(NSEvent @event, NSPoint at)
        {
            if (!((window is { } __swiftOptional10)))
            {
                return;
            }
            ignoringDrag = true;
            keptAt = null;
            __swiftOptional10.setFrameOrigin(at);
            __swiftOptional10.performDrag(with: @event);
            landWhenLetGo();
        }

        private CGVector swipe = CGVector.zero;

        private bool flicked = false;

        public enum Side
        {
            left,
            right,
        }

        public Side? docked;

        public NSPoint? dockedFrom;

        private Side? pulling;

        private NSPoint pullFrom = NSPoint.zero;

        private bool ignoringDrag = false;

        public static readonly double sliver = 10;

        public static readonly double dockAt = 90;

        public static readonly double give = 0.35;

        private DispatchWorkItem? settling;

        private void undock()
        {
            if (!((window is { } __swiftOptional15)))
            {
                return;
            }
            var back = (dockedFrom ?? __swiftOptional15.frame.origin);
            docked = null;
            dockedFrom = null;
            __swiftOptional15.invalidateCursorRects(@for: this);
            glide(to: back, bouncing: true);
        }

        private CADisplayLink? gliding;

        private NSPoint glideFrom = NSPoint.zero;

        private NSPoint glideTo = NSPoint.zero;

        private CFTimeInterval glideStart = 0;

        private bool glideBounces = false;

        private Timer? ticking;

        private void glideStep(CADisplayLink link)
        {
            glideStep();
        }

        private void stopGlide()
        {
            gliding?.invalidate();
            gliding = null;
            ticking?.invalidate();
            ticking = null;
        }

        private double pinching = 0;

        public NSRect? tuckedFrom;

        private NSSize? tuckedMin;

        public void offerMinimize(bool on)
        {
            tuck.isHidden = (!on);
            if ((!on) && (tuckedFrom != null))
            {
                untuck();
            }
        }

        public void benchMinimize()
        {
            offerMinimize(true);
            pressedMinimize();
        }

        private void tuckAway()
        {
            if (!((window is { } __swiftOptional19) && (tuckedFrom == null) && (__swiftOptional19.frame.width > 230)))
            {
                return;
            }
            tuckedFrom = __swiftOptional19.frame;
            tuckedMin = __swiftOptional19.minSize;
            double wide = 220;
            var tall = ((wide * __swiftOptional19.frame.height) / max)(__swiftOptional19.frame.width, 1);
            __swiftOptional19.minSize = new NSSize(width: wide, height: tall);
            var target = new NSRect(x: (__swiftOptional19.frame.maxX - wide), y: __swiftOptional19.frame.minY, width: wide, height: tall);
            if ((area is { } __swiftOptional20))
            {
                target.origin.x = Math.Min(Math.Max(__swiftOptional20.minX, target.minX), (__swiftOptional20.maxX - wide));
                target.origin.y = Math.Min(Math.Max(__swiftOptional20.minY, target.minY), (__swiftOptional20.maxY - tall));
            }
            tuck.image = glyph("plus", 11);
            hideTransport(true);
            NSAnimationContext.runAnimationGroup((context) => { context.duration = (Motion.reduced ? 0 : 0.18); __swiftOptional19.animator().setFrame(target, display: false); });
        }

        private void hideTransport(bool hide)
        {
            rewind.isHidden = hide;
            pause.isHidden = hide;
            forward.isHidden = hide;
            line.isHidden = hide;
        }

        private void pressedMinimize()
        {
            if ((tuckedFrom != null))
            {
                untuck();
            }
            else
            {
                tuckAway();
            }
        }

        private void pressedClose()
        {
            onClose();
        }

        private void pressedReturn()
        {
            onReturn();
        }

        private void pressedRewind()
        {
            onSkip((-15));
        }

        private void pressedForward()
        {
            onSkip(15);
        }

        private void pressedSkipAd()
        {
            onSkipAd();
        }

        private void pressedPause()
        {
            playing.toggle();
            onPlayPause();
        }

        public sealed class Line : NSView
        {
            public double through = 0;
        }
    }
}

internal static class Players
{
    private static readonly List<(string host, string? path)> known = new List<(string host, string? path)> { ("youtube.com", null), ("youtu.be", null), ("netflix.com", null), ("primevideo.com", null), ("amazon.com", "/gp/video"), ("amazon.fr", "/gp/video"), ("amazon.co.uk", "/gp/video"), ("amazon.de", "/gp/video"), ("disneyplus.com", null), ("tv.apple.com", null), ("twitch.tv", null), ("vimeo.com", null), ("dailymotion.com", null), ("max.com", null), ("hbomax.com", null), ("canalplus.com", null), ("mycanal.fr", null), ("arte.tv", null), ("france.tv", null), ("tf1.fr", null), ("6play.fr", null), ("crunchyroll.com", null), ("plex.tv", null), ("peacocktv.com", null), ("hulu.com", null), ("paramountplus.com", null), ("molotov.tv", null), ("ocs.fr", null), ("mubi.com", null), ("criterionchannel.com", null), ("ted.com", null), ("nebula.tv", null), ("curiositystream.com", null) };
}

internal static class Grounded
{
    public static readonly string prefix = "nofloat.";

    public static bool holds(string host)
    {
        return Store.settings.@bool(forKey: (prefix + host.lowercased)());
    }

    public static void set(bool on, string @for)
    {
        if (on)
        {
            Store.settings.set(true, forKey: (prefix + @for.lowercased)());
        }
        else
        {
            Store.settings.removeObject(forKey: (prefix + @for.lowercased)());
        }
    }
}

partial class Browser
{
    public string? groundTitle(Tab tab)
    {
        return groundHost(tab).map((__swiftArg22_0) => (((Grounded.holds(__swiftArg22_0) ? "Enable" : "Disable")) + " Picture in Picture on This Site"));
    }
}

internal sealed class Settling
{
    private Timer? clock;

    private Action? then;

    private bool asking = false;

    private bool drawn = false;

    public void end()
    {
        var then = this.then;
        stop();
        then();
    }

    public void stop()
    {
        clock?.invalidate();
        clock = null;
        then = null;
        asking = false;
        drawn = false;
    }
}

internal static class Isolate
{
    public static readonly string watch = "(function () {\n  if (window.__officeFloatUnseen) return;\n  var stopped = new WeakSet();\n  document.addEventListener('pause', function (e) {\n    if (e.isTrusted && document.visibilityState === 'hidden') stopped.add(e.target);\n  }, true);\n  // Seen again: WebKit has played its own again by now, and one still\n  // paused was paused by hand while out of sight, with the media keys.\n  document.addEventListener('visibilitychange', function () {\n    if (document.visibilityState === 'visible') stopped = new WeakSet();\n  }, true);\n  window.__officeFloatUnseen = function (v) { return v.paused && stopped.has(v); };\n  // The videos heard playing, for `real`: one muted since still counts.\n  var heard = new WeakSet();\n  function listen(e) {\n    var v = e.target;\n    if (v && v.tagName === 'VIDEO' && !v.paused && !v.muted && v.volume > 0) heard.add(v);\n  }\n  ['play', 'playing', 'volumechange'].forEach(function (name) {\n    document.addEventListener(name, listen, true);\n  });\n  window.__officeFloatHeard = function (v) { return heard.has(v) || (!v.muted && v.volume > 0); };\n})();";

    public static readonly string real = "window.__officeFloatOnly = function (v) {\n  var heard = window.__officeFloatHeard ? window.__officeFloatHeard(v) : (!v.muted && v.volume > 0);\n  if (!heard) return false;\n  if (isFinite(v.duration) && v.duration > 0 && v.duration < 10) return false;\n  var b = v.getBoundingClientRect();\n  if (v.videoWidth > 0 && b.width > 0 && b.height > 0 && b.width * b.height < 320 * 180) return false;\n  for (var up = v; up && up !== document.body && up !== document.documentElement; up = up.parentElement) {\n    if (up !== v && up.tagName === 'A' && up.hasAttribute('href')) return false;\n    var name = up.tagName + ' ' + (up.id || '') + ' ' + (typeof up.className === 'string' ? up.className : '');\n    if (/(^|[\\s_-])(preview|thumbnail)(?=$|[\\s_-])/i.test(name) || /(^|[\\s_-])(preview|thumbnail)[A-Z]/.test(name)) return false;\n  }\n  return true;\n};";

    public static readonly string gone = "(function () {\n  if (!document.documentElement.classList.contains('office-floating')) {\n    window.__officeFloatGone = null;\n    return false;\n  }\n  var art = !!window.__officeFloatArt;\n  function shows(v) {\n    return v.isConnected && !v.error && (v.currentSrc || v.srcObject) && v.readyState > 0\n      && (art || v.getClientRects().length > 0);\n  }\n  var v = document.querySelector('video[data-office-float]'), why = null;\n  if (!v || !shows(v)) why = 'gone';\n  else if (v.ended) why = 'ended';\n  if (why) {\n    var all = document.querySelectorAll('video');\n    for (var i = 0; i < all.length; i++) {\n      var one = all[i];\n      if (one !== v && !one.paused && !one.ended && one.readyState >= 2 && shows(one)) { why = null; break; }\n    }\n  }\n  var was = window.__officeFloatGone;\n  if (!why) { window.__officeFloatGone = null; return false; }\n  if (!was || was.why !== why) { window.__officeFloatGone = { why: why, since: Date.now() }; return false; }\n  return Date.now() - was.since >= (why === 'ended' ? 10000 : 1000);\n})();";

    public static readonly string on = "(function () {\n  var videos = document.querySelectorAll('video');\n  var unseen = window.__officeFloatUnseen || function () { return false; };\n  // Floating out on its own, only a video somebody watches (see real).\n  var only = window.__officeFloatOnly;\n  window.__officeFloatOnly = null;\n  // A video with a picture to show, before one without: YouTube Music\n  // plays a song through a video that is hidden, or has no picture at\n  // all, and shows the album's cover beside it. Floated as a video, the\n  // window showed whatever of the player was left, its buttons and tabs.\n  function pictured(v) {\n    var b = v.getBoundingClientRect();\n    return v.videoWidth > 0 && v.videoHeight > 0 && b.width > 0 && b.height > 0;\n  }\n  var best = null, area = 0, blind = null, most = 0;\n  for (var i = 0; i < videos.length; i++) {\n    var v = videos[i];\n    if ((v.paused && !unseen(v)) || v.ended || v.readyState < 2) continue;\n    if (only && !only(v)) continue;\n    var box = v.getBoundingClientRect();\n    if (!pictured(v)) {\n      if (box.width * box.height >= most) { most = box.width * box.height; blind = v; }\n    } else if (box.width * box.height >= area) { area = box.width * box.height; best = v; }\n  }\n  // Such a song floats as its cover: the one the page gives the system\n  // for Now Playing, or else the largest picture in its player. With\n  // neither there is nothing to show, and nothing floats.\n  var art = document.getElementById('office-float-art');\n  if (art) art.remove();\n  window.__officeFloatArt = null;\n  if (!best && blind) {\n    var cover = coverOf(blind);\n    if (!cover) return 'none';\n    best = blind;\n    art = document.createElement('img');\n    art.id = 'office-float-art';\n    art.alt = '';\n    art.src = cover;\n    document.body.appendChild(art);\n    window.__officeFloatArt = function () {\n      var now = coverOf(best);\n      if (now && art.getAttribute('src') !== now) art.src = now;\n    };\n  }\n  function coverOf(v) {\n    try {\n      var meta = navigator.mediaSession && navigator.mediaSession.metadata;\n      var list = meta && meta.artwork ? Array.prototype.slice.call(meta.artwork) : [];\n      var pick = null, side = -1;\n      for (var a = 0; a < list.length; a++) {\n        var n = parseInt(String(list[a].sizes || '0').split('x')[0], 10) || 0;\n        if (list[a].src && n > side) { side = n; pick = list[a].src; }\n      }\n      if (pick) return pick;\n    } catch (e) {}\n    for (var up = v.parentElement; up && up !== document.body && up !== document.documentElement; up = up.parentElement) {\n      var found = null, big = 64 * 64, imgs = up.querySelectorAll('img');\n      for (var k = 0; k < imgs.length; k++) {\n        var r = imgs[k].getBoundingClientRect(), s = getComputedStyle(imgs[k]);\n        if (!imgs[k].currentSrc || s.visibility !== 'visible' || s.opacity === '0') continue;\n        if (r.width * r.height >= big) { big = r.width * r.height; found = imgs[k].currentSrc; }\n      }\n      if (found) return found;\n    }\n    return null;\n  }\n  if (!best) return 'none';\n\n  var r = best.getBoundingClientRect(), vw = best.videoWidth, vh = best.videoHeight;\n  // Where the video was in the page, at what size of page, for the\n  // landing to wait for (see off). Not while the last float is still\n  // landing: the page isn't as it was yet, and the place it is going\n  // back to is the one kept from before. And whether Twitch's chat was\n  // open, for opening it again (see off).\n  var wait = window.__officeFloatWait;\n  if (!window.__officeFloatHome || !(window.__officeFloatLanding || (wait && wait.landing && !wait.settled))) {\n    window.__officeFloatHome = {\n      box: [r.left + scrollX, r.top + scrollY, r.width, r.height],\n      size: [best.offsetWidth, best.offsetHeight],\n      wide: innerWidth, high: innerHeight,\n      chat: !!document.querySelector('.right-column:not(.right-column--collapsed) [data-a-target=\"right-column__toggle-collapse-btn\"]')\n    };\n  }\n  var size = window.__officeFloatHome.size;\n  // And the picture in it, as `contain` fits it. Twitch's player, in its\n  // Studio mode, gives the video the page's whole height and draws the\n  // picture in the middle of it, between black bars: scaled whole, the\n  // bars took up the little window, and the picture a part of it.\n  var shown = size;\n  if (vw && vh && size[0] && size[1]) {\n    var within = Math.min(size[0] / vw, size[1] / vh);\n    shown = [vw * within, vh * within];\n  }\n\n  // A landing still waiting for its tab is called off: the page is out\n  // again.\n  window.__officeFloatLanding = null;\n  window.__officeFloatWait = null;\n  best.setAttribute('data-office-float', '');\n  var sheet = document.getElementById('office-float');\n  if (!sheet) {\n    sheet = document.createElement('style');\n    sheet.id = 'office-float';\n    (document.head || document.documentElement).appendChild(sheet);\n  }\n  // The sheet, for the video laid out at `size` with its picture at\n  // `shown` in it: again each time the little window has been resized\n  // (see refit).\n  function dress(size, shown) { return [\n    'html.office-floating, html.office-floating body {',\n    'background:#000 !important; overflow:hidden !important; margin:0 !important}',\n    'html.office-floating body > * { visibility:hidden !important }',\n    // And everything else, ancestors of the video aside: a part that\n    // makes itself visible again comes back whatever its ancestors say.\n    // YouTube Music's do — its top bar, side drawer, the page's content\n    // and the player bar at the foot, fixed and above the player — and\n    // floating a music video from a playlist, the little window showed\n    // them over the video, the player bar's buttons stacked (idea 933).\n    'html.office-floating body *:not([data-office-float]):not(:has([data-office-float])):not(#office-float-art)',\n    ':not(.player-timedtext):not(.player-timedtext *) { visibility:hidden !important }',\n    'html.office-floating [data-office-float] {',\n    'visibility:visible !important; position:fixed !important;',\n    'left:0 !important; top:0 !important; right:0 !important; bottom:0 !important;',\n    'width:100vw !important; height:100vh !important;',\n    'max-width:none !important; max-height:none !important;',\n    // The player's own box and clipping must not cut off the floating picture.\n    'min-width:0 !important; min-height:0 !important; margin:0 !important; padding:0 !important; border:0 !important;',\n    'clip-path:none !important; mask:none !important; -webkit-mask:none !important;',\n    // Players such as Netflix center the element with a translation.\n    // With our top/left at zero, that moves it out of the floating window.\n    'transform:none !important; translate:none !important; rotate:none !important; scale:none !important;',\n    'opacity:1 !important; object-fit:contain !important; z-index:2147483647 !important}',\n    // Better, where WebKit can divide one length by another: the video\n    // keeps the size it had in its tab, and is only scaled to the\n    // window, its picture as large as it goes whole and in the middle,\n    // and whatever is around the picture off the window's edges. Made the\n    // window's size, its picture is redrawn at that size by another of\n    // WebKit's processes a third of a second after everything else, and\n    // until then it showed at its old size shrunk with the page, in a\n    // part of the window, before growing to fill it.\n    size[0] && size[1] ? [\n      '@supports (scale: calc(100vw / 1px)) {',\n      'html.office-floating [data-office-float] {',\n      '--office-float-by: min(calc(100vw / ' + shown[0] + 'px), calc(100vh / ' + shown[1] + 'px));',\n      'right:auto !important; bottom:auto !important; margin:0 !important; box-sizing:border-box !important;',\n      'width:' + size[0] + 'px !important; height:' + size[1] + 'px !important;',\n      'min-width:0 !important; min-height:0 !important; transform-origin:0 0 !important;',\n      'transform:translate(calc((100vw - ' + size[0] + 'px * var(--office-float-by)) / 2),',\n      ' calc((100vh - ' + size[1] + 'px * var(--office-float-by)) / 2)) scale(var(--office-float-by)) !important}}'\n    ].join('') : '',\n    // Netflix renders timed text after the video, in a layer of its own\n    // beside it or one level up. Keep it above the video without\n    // exposing the rest of the player.\n    'html.office-floating [data-office-float] ~ .player-timedtext,',\n    'html.office-floating :has(> [data-office-float]) > .player-timedtext,',\n    'html.office-floating :has([data-office-float]) > .player-timedtext {',\n    'visibility:visible !important; z-index:2147483647 !important}',\n    // Fixed or not, the video is still cut to the box of any ancestor\n    // that clips — YouTube's player does — and in a window this small\n    // that box sits partly or wholly off screen, more so on a page that\n    // was scrolled. That was the black window.\n    'html.office-floating body :has([data-office-float]) {',\n    'overflow:visible !important;',\n    // And fixed is only fixed to the window while no ancestor makes a\n    // box of its own for it: a transform, a filter, containment, a\n    // perspective, a backdrop, a container query — Twitch's player has\n    // some — and the video was placed and sized inside that box instead,\n    // part of it or none of it in the window. An ancestor drawn only\n    // when on screen (content-visibility) wasn't drawn at all once the\n    // rest of the page was hidden, and one faded out hid the video too.\n    'transform:none !important; translate:none !important; rotate:none !important; scale:none !important;',\n    'filter:none !important; backdrop-filter:none !important; -webkit-backdrop-filter:none !important;',\n    'perspective:none !important; contain:none !important; container-type:normal !important;',\n    'will-change:auto !important; content-visibility:visible !important;',\n    // A transform on its way somewhere wins over all of this until it\n    // gets there: YouTube Music's player slides up over the page, and\n    // left before it had, or out of sight, where it never moves, the\n    // video was a window's height below the little window.\n    'transition:none !important; animation:none !important;',\n    'clip-path:none !important; mask:none !important; -webkit-mask:none !important;',\n    'opacity:1 !important}',\n    // The player's own controls would sit under ours, and two sets of\n    // buttons on one small window is one set too many.\n    'html.office-floating [data-office-float]::-webkit-media-controls {',\n    'display:none !important}',\n    // A song's cover, over the whole window and whatever is under it.\n    'html.office-floating #office-float-art {',\n    'visibility:visible !important; display:block !important; position:fixed !important;',\n    'left:0 !important; top:0 !important; width:100vw !important; height:100vh !important;',\n    'margin:0 !important; padding:0 !important; border:0 !important; background:#000 !important;',\n    'object-fit:contain !important; opacity:1 !important; transform:none !important;',\n    'z-index:2147483647 !important; pointer-events:none !important}',\n    'html:not(.office-floating) #office-float-art { display:none !important}'\n  ].join(''); }\n  sheet.textContent = dress(size, shown);\n  document.documentElement.classList.add('office-floating');\n\n  // And so does the page's own class list. Discord writes the root's\n  // classes over whole as the window loses focus, which is as the\n  // video floats out: the mark went with them, nothing was hidden any\n  // more, and the little window showed the whole of Discord (#2379).\n  // Put back the moment it goes, until the page lands (off unwatches\n  // before it takes the class away itself).\n  var keepRoot = new MutationObserver(function () {\n    var root = document.documentElement;\n    if (!root.classList.contains('office-floating')) root.classList.add('office-floating');\n  });\n  keepRoot.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });\n\n  // The mark has to be defended.\n  //\n  // Everything but the marked element is hidden, so the moment a player\n  // rebuilds its DOM — and they all do, on a quality change, an ad break,\n  // a React re-render — the mark goes with the old element and the window\n  // turns pure black while still holding a perfectly live page. That is the\n  // black rectangle, and it is not an orphaned window at all.\n  //\n  // So the mark is put back on whatever is playing now, for as long as\n  // the page is out: when a video starts to play, within a quarter of a\n  // second of the page's elements changing or the mark being taken off\n  // (a player rebuilding itself does both), and every two seconds for a\n  // page that does neither. It was every quarter of a second whether\n  // anything had changed or not.\n  if (window.__officeFloatUnwatch) window.__officeFloatUnwatch();\n  clearInterval(window.__officeFloatWatch);\n  var remark = function () {\n    // The next song's cover, once the page has it.\n    if (window.__officeFloatArt) window.__officeFloatArt();\n    if (document.querySelector('[data-office-float]')) return;\n    var again = null, most = 0;\n    var all = document.querySelectorAll('video');\n    for (var j = 0; j < all.length; j++) {\n      var one = all[j];\n      if (one.paused || one.ended || one.readyState < 2) continue;\n      var shape = one.getBoundingClientRect();\n      if (shape.width * shape.height >= most) {\n        most = shape.width * shape.height;\n        again = one;\n      }\n    }\n    if (again) again.setAttribute('data-office-float', '');\n  };\n  var queued = null;\n  var changes = new MutationObserver(function () {\n    if (!queued) queued = setTimeout(function () { queued = null; remark(); }, 250);\n  });\n  changes.observe(document.documentElement, {\n    childList: true, subtree: true, attributes: true, attributeFilter: ['data-office-float']\n  });\n  // Media events don't bubble: caught on the way down.\n  document.addEventListener('playing', remark, true);\n  window.__officeFloatWatch = setInterval(remark, 2000);\n\n  // Scaled, the video kept the size it had in its tab, and that is the\n  // size a player sees: hls.js, dash.js, Shaka and Bitmovin choose a\n  // stream's quality from the video's own size (clientWidth × the\n  // screen's scale) and measure it again on a resize or as a\n  // ResizeObserver says. F1 TV's dropped in a small window and stayed\n  // low with the window made nearly the screen's size (idea 1413). So\n  // once the window has kept still for a moment, the video is laid out\n  // at the size it is seen at, the scale back to 1, and the page told.\n  // Not on each step of a resize: every one would be a relayout, and\n  // the picture redrawn at the new size a moment after the rest.\n  var fitting = null;\n  var refit = function () {\n    clearTimeout(fitting);\n    fitting = setTimeout(function () {\n      fitting = null;\n      if (!document.documentElement.classList.contains('office-floating')) return;\n      if (!size[0] || !size[1] || !shown[0] || !shown[1] || !innerWidth || !innerHeight) return;\n      var by = Math.min(innerWidth / shown[0], innerHeight / shown[1]);\n      if (!(by > 0) || Math.abs(by - 1) * Math.max(size[0], size[1]) < 2) return;\n      size = [size[0] * by, size[1] * by];\n      shown = [shown[0] * by, shown[1] * by];\n      var now = document.getElementById('office-float');\n      if (now) now.textContent = dress(size, shown);\n      // Players that measure on the window's resize, measured before\n      // this: once more, at the new size.\n      dispatchEvent(new Event('resize'));\n    }, 400);\n  };\n  if (size[0] && size[1]) {\n    addEventListener('resize', refit);\n    refit();\n  }\n  window.__officeFloatUnwatch = function () {\n    changes.disconnect();\n    keepRoot.disconnect();\n    clearTimeout(queued);\n    clearTimeout(fitting);\n    removeEventListener('resize', refit);\n    document.removeEventListener('playing', remark, true);\n    window.__officeFloatUnwatch = null;\n  };\n\n  // Where the picture is once the rest of the page is out of the way,\n  // as large as it goes whole and in the middle, for cutting it out of a\n  // picture of the page taken then (Float.still, Browser.lift).\n  // A cover has no frame to cut out yet: the window's black until it is in.\n  if (window.__officeFloatArt) return { floating: true, page: [innerWidth, innerHeight] };\n  var whole = shown[0] && shown[1] ? shown : [vw, vh];\n  var by = Math.min(innerWidth / whole[0], innerHeight / whole[1]) || 0;\n  var alone = [(innerWidth - whole[0] * by) / 2, (innerHeight - whole[1] * by) / 2, whole[0] * by, whole[1] * by];\n  return { floating: true, alone: alone, page: [innerWidth, innerHeight] };\n})();";

    public static readonly string baseSheet = "html.office-floating, html.office-floating body {background:#000 !important; overflow:hidden !important; margin:0 !important}html.office-floating body > * { visibility:hidden !important }html.office-floating [data-office-float] {visibility:visible !important; position:fixed !important;left:0 !important; top:0 !important; right:0 !important; bottom:0 !important;width:100vw !important; height:100vh !important;max-width:none !important; max-height:none !important;min-width:0 !important; min-height:0 !important; margin:0 !important; padding:0 !important; border:0 !important;clip-path:none !important; mask:none !important; -webkit-mask:none !important;transform:none !important; translate:none !important; rotate:none !important; scale:none !important;opacity:1 !important; z-index:2147483647 !important}html.office-floating body :has([data-office-float]) {overflow:visible !important;transform:none !important; translate:none !important; rotate:none !important; scale:none !important;filter:none !important; backdrop-filter:none !important; -webkit-backdrop-filter:none !important;perspective:none !important; contain:none !important; container-type:normal !important;will-change:auto !important; content-visibility:visible !important;transition:none !important; animation:none !important;clip-path:none !important; mask:none !important; -webkit-mask:none !important;opacity:1 !important}";

    public static string videoArea(bool quietly)
    {
        return (((quietly ? real : "")) + "(function () {\n  var videos = document.querySelectorAll('video');\n  var unseen = window.__officeFloatUnseen || function () { return false; };\n  var only = window.__officeFloatOnly;\n  window.__officeFloatOnly = null;\n  var best = 0;\n  for (var i = 0; i < videos.length; i++) {\n    var v = videos[i];\n    if ((v.paused && !unseen(v)) || v.ended || v.readyState < 2) continue;\n    if (only && !only(v)) continue;\n    var b = v.getBoundingClientRect();\n    var area = b.width * b.height;\n    if (area > best) best = area;\n  }\n  return best;\n})();");
    }

    public static readonly string frameGone = "(function () {\n  if (!document.documentElement.classList.contains('office-floating')) {\n    window.__officeFloatGone = null;\n    return false;\n  }\n  var f = document.querySelector('iframe[data-office-float]');\n  var ok = f && f.isConnected && f.getClientRects().length > 0;\n  if (ok) { window.__officeFloatGone = null; return false; }\n  var was = window.__officeFloatGone;\n  if (!was || was.why !== 'frame-gone') { window.__officeFloatGone = { why: 'frame-gone', since: Date.now() }; return false; }\n  return Date.now() - was.since >= 1000;\n})();";

    public static readonly string settled = "!!(window.__officeFloatWait && window.__officeFloatWait.settled)";

    public static readonly string toggle = "(function () {\n  var video = document.querySelector('[data-office-float]')\n    || document.querySelector('video');\n  if (!video) return true;\n  if (video.paused) { video.play(); } else { video.pause(); }\n  return !video.paused;\n})();";

    public static readonly string off = "(function () {\n  // The engine may have put the video in its own floating window as well —\n  // some players ask for that themselves. Leaving one and not the other\n  // leaves you with two.\n  try {\n    var out = document.querySelector('video[data-office-float]')\n      || document.querySelector('video');\n    if (out) {\n      if (out.webkitPresentationMode === 'picture-in-picture') {\n        out.webkitSetPresentationMode('inline');\n      }\n      if (document.pictureInPictureElement && document.exitPictureInPicture) {\n        document.exitPictureInPicture();\n      }\n    }\n  } catch (e) {}\n\n  var root = document.documentElement;\n  var landing = window.__officeFloatLanding = {};\n  var wait = window.__officeFloatWait = { settled: false, landing: true };\n  function put() {\n    // Floated again in the meantime: that is the float's now.\n    if (window.__officeFloatLanding !== landing) return;\n    window.__officeFloatLanding = null;\n    if (window.__officeFloatUnwatch) window.__officeFloatUnwatch();\n    clearInterval(window.__officeFloatWatch);\n    window.__officeFloatWatch = null;\n    root.classList.remove('office-floating');\n    var sheet = document.getElementById('office-float');\n    if (sheet) sheet.textContent = '';\n    var video = document.querySelector('[data-office-float]');\n    if (video) video.removeAttribute('data-office-float');\n    var art = document.getElementById('office-float-art');\n    if (art) art.remove();\n    window.__officeFloatArt = null;\n    settle(video);\n    reopen();\n    redraw(video);\n  }\n  // Put back while its tab wasn't in front (the little window closed\n  // from another tab), the video was sized to the tab again only as the\n  // tab came back, and WebKit went on drawing its picture at the little\n  // window's size, in the corner of the player, until something built\n  // it anew: full screen, or a reload. Taken out of the layout for a\n  // frame once its tab is in front, it is drawn at its own size.\n  function redraw(video) {\n    if (document.visibilityState !== 'hidden') return;\n    document.addEventListener('visibilitychange', function seen() {\n      if (document.visibilityState !== 'visible') return;\n      document.removeEventListener('visibilitychange', seen);\n      // Laid out at the tab's size first.\n      requestAnimationFrame(function () {\n        requestAnimationFrame(function () {\n          if (root.classList.contains('office-floating')) return;\n          var v = video && video.isConnected ? video : document.querySelector('video');\n          if (!v || v.tagName !== 'VIDEO') return;\n          var shown = v.style.display;\n          v.style.display = 'none';\n          requestAnimationFrame(function () { v.style.display = shown; });\n        });\n      });\n    });\n  }\n  // Twitch, in its Studio mode, folds its chat away in a page as narrow as\n  // the little window, and opens it again only when asked: back in its\n  // tab, the chat stayed shut. Asked here, if it was open as the video\n  // went out, once the page is the tab's size again.\n  function reopen() {\n    var home = window.__officeFloatHome;\n    if (!home || !home.chat || root.classList.contains('office-floating')) return;\n    if (innerWidth === wide && innerHeight === high) {\n      // Put back by the clock, its tab not in front: once it is.\n      addEventListener('resize', function again() {\n        removeEventListener('resize', again);\n        reopen();\n      });\n      return;\n    }\n    var shut = document.querySelector('.right-column--collapsed [data-a-target=\"right-column__toggle-collapse-btn\"]');\n    if (shut) shut.click();\n  }\n  // The tab covers the page with a picture of it as it was left, until\n  // it is that again (Browser.land). Put back, the page still has the\n  // player at the size it was given in the little window, and a player\n  // such as YouTube's measures again on a clock of its own, half a\n  // second later. So: settled once the video is back where it was, at\n  // the size it was, in a page of the size it was, looked at as each\n  // frame is drawn. A window resized meanwhile has no such place to go\n  // back to, and settles once the video has kept still for 0.3 s.\n  function settle(video) {\n    var home = window.__officeFloatHome, began = Date.now(), last = null, still = 0;\n    function near(a, b) {\n      for (var i = 0; i < 4; i++) if (Math.abs(a[i] - b[i]) > 2) return false;\n      return true;\n    }\n    function done() { wait.settled = true; }\n    (function frame() {\n      if (window.__officeFloatWait !== wait) return;\n      var v = video && video.isConnected ? video : document.querySelector('video');\n      if (!home || !v || Date.now() - began > 3000) return done();\n      var r = v.getBoundingClientRect(), box = [r.left + scrollX, r.top + scrollY, r.width, r.height];\n      if (innerWidth === home.wide && innerHeight === home.high) {\n        if (near(box, home.box)) return done();\n      } else {\n        still = last && near(box, last) ? still || Date.now() : 0;\n        last = box;\n        if (still && Date.now() - still >= 300) return done();\n      }\n      requestAnimationFrame(frame);\n    })();\n  }\n  // Each frame until the page is laid out at another size than the\n  // little window's — the tab's — and its player has had that frame's\n  // resize to fit the video to it. A page not drawn, its tab no longer\n  // the one in front, is put back by the clock.\n  var wide = innerWidth, high = innerHeight, began = Date.now();\n  (function frame() {\n    if (window.__officeFloatLanding !== landing) return;\n    if (innerWidth !== wide || innerHeight !== high || Date.now() - began > 400) return put();\n    requestAnimationFrame(frame);\n  })();\n  setTimeout(put, 1000);\n  return 'landing';\n})();";
}
