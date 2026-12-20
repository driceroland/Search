import Carbon.HIToolbox
import WebKit

/// Find and activate the Skip Ad button belonging to the video that's out.
enum YouTubePiPSkip {
    static let key = "float.youtubeSkipAd"
    static let accessKey = "9"
    static let accessKeyCode = UInt16(kVK_ANSI_9)

    static var enabled: Bool {
        Store.settings.bool(forKey: key)
    }

    static func isYouTube(_ url: URL?) -> Bool {
        guard let host = url?.host(percentEncoded: false)?.lowercased() else {
            return false
        }
        return YouTubeAds.hostsThisRun.contains(host)
    }

    // Float hides the page with visibility, so there the player's layout
    // and enabled state tell us whether the button would be available.
    private static let findButton = """
    function findButton(video) {
      var player = video && video.closest('.html5-video-player.ad-showing');
      if (!player) return null;
      var buttons = player.querySelectorAll('button.ytp-skip-ad-button, button.ytp-ad-skip-button-modern, button.ytp-ad-skip-button');
      for (var button of buttons) {
        if (button.closest('[hidden], [inert], [aria-hidden="true"], [aria-disabled="true"], :disabled')) continue;
        var rect = button.getBoundingClientRect();
        if (!rect.width || !rect.height) continue;
        if (getComputedStyle(button).pointerEvents === 'none') continue;
        var hidden = false;
        for (var node = button; node && node !== player; node = node.parentElement) {
          if (getComputedStyle(node).opacity === '0' || node.style?.visibility === 'hidden') {
            hidden = true;
            break;
          }
        }
        if (!hidden) return button;
      }
      return null;
    }
    """

    static func floating(hosts: [String], arm: Bool = false) -> String {
        return """
        (function () {
          if (!\(YouTubeAds.hostList(hosts)).includes(location.hostname)) return false;
          \(findButton)
          \(arm ? armAccessKey : "")
          var button = findButton(document.querySelector('video[data-office-float]'));
          if (!button) return false;
          \(arm ? "return armAccessKey(button);" : "return true;")
        })()
        """
    }

    @MainActor static func activate(_ page: WKWebView, armed mode: Any?) {
        guard page.window != nil,
              enabled,
              isYouTube(page.url),
              let mode = mode as? String,
              mode == "control-option" || mode == "control" else {
            return
        }
        let flags: NSEvent.ModifierFlags = mode == "control-option" ? [.control, .option] : .control
        if PageHands.key(page, code: accessKeyCode, characters: accessKey, flags: flags) != nil {
            Store.interacted(with: page)
        }
    }

    /// YouTube can ignore HTMLElement.click(). An access key asks WebKit
    /// itself to activate the button when the user's press reaches the page.
    private static let armAccessKey = """
    function armAccessKey(button) {
      var key = '\(accessKey)';
      if (document.querySelector('[accesskey="' + key + '"]')) return false;

      var previous = button.getAttribute('accesskey');
      button.setAttribute('accesskey', key);
      var label = button.accessKeyLabel;
      function restore() {
        clearTimeout(timeout);
        button.removeEventListener('click', accepted, true);
        if (button.getAttribute('accesskey') !== key) return;
        if (previous === null) button.removeAttribute('accesskey');
        else button.setAttribute('accesskey', previous);
      }
      function accepted(event) {
        if (event.isTrusted) restore();
      }
      button.addEventListener('click', accepted, true);
      var timeout = setTimeout(restore, 500);
      if (!label || !label.includes('⌃')) { restore(); return false; }
      return label.includes('⌥') ? 'control-option' : 'control';
    }
    """
}
