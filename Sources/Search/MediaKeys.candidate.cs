// Generated from Sources/Search/MediaKeys.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class MediaKeysKeeper
{
    public Func<bool> active = () => (NSApp?.isActive ?? false);

    public Func<bool> keepsInBackground = () => Shared.prefs.keepsMediaKeys;

    public bool keeping = false;

    private NSObjectProtocol? leaving;

    public HandsKeysBack? left()
    {
        if (!((!keepsInBackground)()))
        {
            return null;
        }
        try
        {
            return (keeping ? last : null);
        }
        finally
        {
            keeping = false;
        }
    }

    public void settingChanged()
    {
        if (!((!active)()))
        {
            return;
        }
        left()?.handBack();
    }
}

internal sealed class MediaKeys : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeMedia";

    public static readonly TimeInterval wait = 10;

    public List<WKFrameInfo> frames = new List<WKFrameInfo> {  };

    public static readonly string watch = "(function () {\n  if (window.__officeMedia) return;\n  // Played here at some point: only these were ever the Now Playing one.\n  // Held: muted here, to be unmuted when they play.\n  var played = new WeakSet(), held = new WeakSet(), watched = new WeakSet(), told = false;\n  function plays(e) {\n    // Only the element's own play counts: a page's synthetic 'play'\n    // event neither marks it as played nor unmutes what Search holds.\n    if (!e.isTrusted) return;\n    var el = e.target;\n    played.add(el);\n    if (held.has(el)) { held.delete(el); el.muted = false; }\n  }\n  function unhold(e) {\n    // A reused player moving to the next track (a playlist in a background\n    // tab) gets its sound back before play() runs, so WebKit never sees a\n    // muted video trying to start behind another tab.\n    if (!e.isTrusted) return;\n    var el = e.target;\n    if (held.has(el)) { held.delete(el); el.muted = false; }\n  }\n  function changed(e) {\n    // Unmuted by the page, or its controls, while held: theirs wins.\n    if (held.has(e.target) && !e.target.muted) held.delete(e.target);\n  }\n  window.__officeMedia = function () {\n    document.querySelectorAll('audio, video').forEach(function (el) {\n      if (!el.paused || el.muted || held.has(el) || !played.has(el) || el.webkitPresentationMode === 'picture-in-picture') return;\n      held.add(el);\n      // Its own ears too: taken out of the page, or the page's listeners\n      // wiped by document.open(), it still hears its play.\n      if (!watched.has(el)) {\n        watched.add(el);\n        el.addEventListener('play', plays, true);\n        el.addEventListener('emptied', unhold, true);\n        el.addEventListener('loadstart', unhold, true);\n        el.addEventListener('volumechange', changed, true);\n      }\n      el.muted = true;\n    });\n  };\n  document.addEventListener('play', function (e) {\n    if (!e.isTrusted) return;\n    plays(e);\n    // A frame below the page says once that it plays, to be looked in.\n    if (!told && window.top !== window) {\n      told = true;\n      var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeMedia;\n      if (relay) relay.postMessage('plays');\n    }\n  }, true);\n  document.addEventListener('emptied', unhold, true);\n  document.addEventListener('loadstart', unhold, true);\n  document.addEventListener('volumechange', changed, true);\n  // The page's own document and any embedded frame say whether a video\n  // is playing, each time that changes: leaving the tab then reaches for\n  // the floating window only when there is something to float (see\n  // Browser.lift). A muted video plays without a sound, so the tab's\n  // speaker can't tell. The same videos Isolate.on looks through.\n  var fid = window.top === window ? 'main' : Math.random().toString(36).slice(2);\n  var playing = false;\n  function sendState(now) {\n    var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeMedia;\n    if (relay) relay.postMessage({ id: fid, playing: now });\n  }\n  function playback(e) {\n    // WebKit pausing a silent video as its page goes out of sight is no\n    // stop: it floats all the same (see Isolate.watch), and is read\n    // again once the page can be seen.\n    if (e && e.type === 'pause' && e.isTrusted && document.visibilityState === 'hidden') return;\n    var now = false, videos = document.getElementsByTagName('video');\n    for (var i = 0; i < videos.length; i++) {\n      if (!videos[i].paused && !videos[i].ended) { now = true; break; }\n    }\n    if (now === playing) return;\n    playing = now;\n    sendState(now);\n  }\n  ['play', 'playing', 'pause', 'ended', 'emptied'].forEach(function (name) {\n    document.addEventListener(name, playback, true);\n  });\n  document.addEventListener('visibilitychange', function () {\n    if (document.visibilityState === 'visible') playback();\n  }, true);\n  // Clear a subframe's playing flag when it navigates away or is removed\n  // from the host document so tab.playingVideo does not stay stuck true.\n  if (window.top !== window) {\n    var clear = function () {\n      if (!playing) return;\n      playing = false;\n      sendState(false);\n    };\n    window.addEventListener('pagehide', clear);\n    window.addEventListener('beforeunload', clear);\n  }\n  // Back from the back-forward cache, the browser has forgotten: said again.\n  window.addEventListener('pageshow', function (e) {\n    if (!e.persisted) return;\n    playing = null;\n    playback();\n  });\n})();";

    public static readonly string hush = "window.__officeMedia && window.__officeMedia(); 0";
}
