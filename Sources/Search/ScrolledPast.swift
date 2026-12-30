import WebKit

/// Settings › Video › Float the video on its own › Float a video you scroll past.
///
/// The page says when the video you are watching leaves its sight, and when it
/// comes back: an IntersectionObserver on that video, in Search's world, so
/// nothing runs while nothing changes. It goes into macOS's picture in picture
/// whichever floating video is chosen: Search's own window takes the whole
/// page along with the video (Float.swift), and the rest of the page is what
/// you scrolled down to read.
enum ScrolledPast {
    static let key = "float.scrolled"
    static var on: Bool { Store.settings.bool(forKey: key) }

    /// What pages said on a test run, which puts no picture in picture on
    /// anybody's screen.
    @MainActor static var said: [Bool] = []

    /// The page's own document only. Told over MediaKeys' handler as
    /// { past: true } once less than 55% of the video is in sight, and
    /// { past: false } once that much is again. A video counts only once it
    /// has been in sight, and is told once each way: brought back by hand, it
    /// stays in its page until it has been seen there again.
    static let watch = """
    (function () {
      if (window.__officePastOff) return;
      var video = null, seen = false, past = false, said = false, timer = null;
      var ears = new AbortController();
      var eye = new IntersectionObserver(function (entries) {
        var last = entries[entries.length - 1];
        // Out in Search's own window, the page is laid out around the video.
        if (last.target !== video || document.documentElement.classList.contains('office-floating')) return;
        var shown = last.isIntersecting && last.intersectionRatio >= 0.55;
        if (shown) seen = true;
        past = seen && !shown;
        settle();
      }, { threshold: 0.55 });
      // A moment later: a fling past the video and back is no leaving it.
      function settle() {
        clearTimeout(timer);
        timer = setTimeout(function () {
          // Held in sight for its way out (NativePiP.inSight).
          if (window.__officeFlying) return settle();
          if (!video || past === said) return;
          if (past && (video.paused || !video.getClientRects().length)) return;
          said = past;
          webkit.messageHandlers.officeMedia.postMessage({ past: said });
        }, 250);
      }
      // The largest playing video somebody watches. Paused, it is still the
      // one: paused in picture in picture, it comes back all the same.
      function pick() {
        if (video && video.webkitPresentationMode === 'picture-in-picture') return;
        \(Isolate.real)
        var real = window.__officeFloatOnly, best = null, area = 0;
        window.__officeFloatOnly = null;
        document.querySelectorAll('video').forEach(function (v) {
          if (v.paused || v.ended || !real(v)) return;
          var box = v.getBoundingClientRect();
          if (box.width * box.height > area) { area = box.width * box.height; best = v; }
        });
        if (best && best !== video) {
          eye.disconnect();
          video = best;
          seen = past = said = false;
          eye.observe(video);
        }
        settle();
      }
      ['playing', 'volumechange'].forEach(function (name) {
        document.addEventListener(name, pick, { capture: true, signal: ears.signal });
      });
      window.__officePastOff = function () {
        ears.abort();
        eye.disconnect();
        clearTimeout(timer);
        window.__officePastOff = null;
      };
      pick();
    })();
    """

    /// For a page already up when it is turned off.
    static let off = "window.__officePastOff && window.__officePastOff(); 0"

    /// The page scrolled to the video that was sent out of it
    /// (NativePiP.script), once it is brought back by hand.
    static let toVideo = """
    (function () {
      var v = window.__officePictured;
      if (!v || !v.isConnected) return false;
      v.scrollIntoView({ block: 'center', behavior: 'smooth' });
      return true;
    })();
    """
}
