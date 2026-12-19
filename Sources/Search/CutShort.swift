import Foundation

/// A page whose connection dropped after it arrived (WebKit's didFail on a
/// committed load): kept when it already shows something, covered with the
/// failure when it is blank (see Browser.fail).
enum CutShort {
    /// Run in Search's world on the page that was cut short: whether its
    /// document has anything to see, text or a picture, video or frame.
    static let script = """
    (() => {
      const body = document.body;
      if (!body) return false;
      if ((body.innerText || "").trim().length > 0) return true;
      return !!document.querySelector("video, img, canvas, svg, iframe, embed, object");
    })()
    """

    /// The script's answer: only a plain yes keeps the page; no answer (a
    /// page that can't be asked) covers it as before.
    static func keepsPage(_ answer: Any?) -> Bool {
        (answer as? Bool) == true
    }
}
