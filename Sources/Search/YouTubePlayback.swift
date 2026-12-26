// After an ad, YouTube reuses the video, requests play on a fresh MediaSource,
// then seeks to the resume point. On macOS 27.3 a plain WKWebView can report
// playing with a full buffer and a stopped clock in that order (#2794).
// Pass on that play request once the seek finishes. No restart or new seek.
enum YouTubePlayback {
    static func script(hosts: [String]) -> String {
        """
        (() => {
          'use strict';
          if (!\(YouTubeAds.hostList(hosts)).includes(location.hostname)) return;
          const restore = new WeakMap();
          document.addEventListener('playing', ({target: video}) => {
            if (!(video instanceof HTMLVideoElement)) return;
            restore.get(video)?.();
            if (!video.closest('.html5-video-player.ad-showing') || !video.currentSrc ||
                Object.hasOwn(video, 'play') || Object.hasOwn(video, 'pause') ||
                !Object.isExtensible(video)) return;

            // Only this ad's element, until it plays again. The player can
            // still say ad-showing when it calls play on the next source.
            const ad = video.currentSrc, {play, pause} = video;
            let pending;
            function request(...args) {
              if (this !== video || video.play !== request) return play.apply(this, args);
              const src = video.src;
              if (pending?.src === src) return pending.promise;
              pending?.cancel();
              if (src === ad || !src.startsWith('blob:') || video.srcObject ||
                  !video.paused || video.error || !video.isConnected || video.preload !== 'auto' ||
                  (video.readyState >= 3 && !video.seeking)) return play.apply(video, args);

              // canplay can precede seeked or follow it. A pause or a
              // different source must never leave a late play behind.
              const events = ['canplay', 'seeked', 'loadstart', 'emptied', 'error'];
              let resolve, reject;
              const promise = new Promise((ok, fail) => { resolve = ok; reject = fail; });
              function finish() {
                pending = null;
                for (const name of events) video.removeEventListener(name, check);
              }
              function cancel() {
                finish();
                reject(new DOMException('Playback interrupted', 'AbortError'));
              }
              function check() {
                if (video.src !== src || video.srcObject || video.error || !video.isConnected) return cancel();
                if (video.currentSrc !== src || video.seeking || video.readyState < 3) return;
                finish();
                resolve(play.apply(video, args));
              }
              pending = {src, promise, cancel};
              for (const name of events) video.addEventListener(name, check);
              return promise;
            }
            function stop(...args) {
              if (this === video) pending?.cancel();
              return pause.apply(this, args);
            }
            video.play = request;
            video.pause = stop;
            restore.set(video, () => {
              pending?.cancel();
              if (video.play === request) delete video.play;
              if (video.pause === stop) delete video.pause;
              restore.delete(video);
            });
          }, true);
        })();
        """
    }
}
