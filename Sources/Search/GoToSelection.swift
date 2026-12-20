import AppKit
import WebKit

// Go to a selected address from the right-click menu, as Safari, Chrome and
// Dia have it: select "example.com" on a page, right-click, and the menu has
// Go to example.com above Search with…, which opens it in a new tab rather
// than searching for the words. Settings › Mouse and key habits.
//
// WebKit's menu is made before any script could be asked what is selected,
// and Search with reads it only as the item is chosen (PageView.selected).
// An item named for the address has to know it as the menu opens, so each
// frame tells this app what is selected on the right-click itself, as
// ImageRelay tells it which picture: the message goes out before WebKit's
// menu does, on the same line, and arrives first.

final class SelectionRelay: NSObject, WKScriptMessageHandler {
    static let name = "officeSelection"

    weak var tab: Tab?

    /// Every frame, in Search's world: a frame's selection is its own, and
    /// one of another site can't be read from the page above it. The words
    /// in a text field are the field's, so a field with the caret in it is
    /// read first, as PageView.selected does; a password field gives nothing.
    static let watch = """
    (function () {
      if (window.__officeSelection) return;
      window.__officeSelection = true;
      function read() {
        var el = document.activeElement;
        if (el && el.tagName === 'INPUT' && el.type === 'password') return '';
        if (el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT')) {
          try {
            var from = el.selectionStart, to = el.selectionEnd;
            if (typeof from === 'number' && typeof to === 'number' && to > from) return el.value.slice(from, to);
          } catch (e) {}
        }
        var s = document.getSelection();
        return s ? s.toString() : '';
      }
      document.addEventListener('contextmenu', function (e) {
        // A right-click of yours only: a page can dispatch one itself.
        if (!e.isTrusted) return;
        var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeSelection;
        if (!relay) return;
        var el = document.activeElement;
        var text = read();
        // On a link, the words selected must be on that link (#2532): a
        // selection left elsewhere on the page is no part of its menu.
        var link = e.target && e.target.closest ? e.target.closest('a[href]') : null;
        if (link && text && !(el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT'))) {
          var s = document.getSelection();
          var on = false;
          try { on = !!(s && s.rangeCount && s.getRangeAt(0).intersectsNode(link)); } catch (x) {}
          if (!on) text = '';
        }
        // An address is short; a page selected whole is not one.
        relay.postMessage({ text: text.length > 2048 ? '' : text });
      }, true);
    })();
    """

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let text = (message.body as? [String: Any])?["text"] as? String ?? ""
        MainActor.assumeIsolated { [weak self] in
            self?.tab?.built?.keepSelection(text)
        }
    }
}

/// What a selection is as a place to go: the address in it, or nil.
enum SelectedAddress {
    /// How long a selection told by the page stays the menu's: the menu
    /// comes up at once, and the next right-click tells its own.
    static let fresh: TimeInterval = 1

    /// The address the selected words are, or the one address in them.
    ///
    /// Taken whole first, as the address field takes what is typed
    /// (Address.url): "example.com", "localhost:3000/x", "https://a.b/c".
    /// What prose puts around an address goes first — quotes, brackets,
    /// a full stop or comma after it — and an address the page broke over
    /// two lines is joined again. Failing that, words with exactly one
    /// address in them ("see example.com/docs for more") give that one;
    /// two or more give nothing, as there is no telling which was meant.
    /// Only places the window shows itself, on the web or this Mac's
    /// network: never mailto:, javascript: or a file.
    static func url(in selection: String) -> URL? {
        let text = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 2048 else {
            return nil
        }
        if let whole = whole(text) {
            return whole
        }
        return within(text)
    }

    private static func whole(_ text: String) -> URL? {
        var candidate = text
        // An address the page wrapped: no spaces, only the break.
        if candidate.contains(where: \.isNewline) {
            let lines = candidate.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            guard lines.allSatisfy({ !$0.contains(" ") }) else {
                return nil
            }
            candidate = lines.joined()
        }
        candidate = trimmed(candidate)
        guard !candidate.isEmpty, !candidate.contains(where: \.isWhitespace) else {
            return nil
        }
        return web(Address.url(from: candidate))
    }

    /// The one address among the words, found as Mail and Notes find them.
    private static func within(_ text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        let found = detector.matches(in: text, options: [], range: range).compactMap { match -> URL? in
            guard let url = match.url else {
                return nil
            }
            // The detector makes "example.com" http://; the address field's
            // reading of the words it saw puts https first, as typing does.
            if let span = Range(match.range, in: text), let typed = whole(String(text[span])) {
                return typed
            }
            return web(url)
        }
        // What the detector leaves out: a word written with its scheme, and
        // this Mac or the network by its name or number, localhost:3000 or
        // 192.168.1.20/admin. A bare dotted word stays the detector's, which
        // knows Node.js is no website.
        let words = text.split(whereSeparator: \.isWhitespace).compactMap { word -> URL? in
            let w = trimmed(String(word))
            let head = w.lowercased().prefix { $0 != "/" && $0 != ":" }
            let numbered = head.split(separator: ".", omittingEmptySubsequences: false).count == 4
                && head.split(separator: ".").allSatisfy { UInt8($0) != nil }
            guard w.contains("://") || head == "localhost" || numbered else {
                return nil
            }
            return whole(w)
        }
        let all = found + words
        let distinct = Set(all.map(\.absoluteString))
        guard distinct.count == 1 else {
            return nil
        }
        return all.first
    }

    /// Quotes, brackets and sentence punctuation that prose puts around an
    /// address, taken off its ends. A closing bracket stays when the
    /// address opened one (en.wikipedia.org/wiki/Swift_(language)).
    static func trimmed(_ text: String) -> String {
        let pairs: [Character: Character] = [
            "(": ")",
            "[": "]",
            "<": ">",
            "{": "}",
            "\"": "\"",
            "'": "'",
            "\u{201C}": "\u{201D}",
            "\u{2018}": "\u{2019}",
            "\u{00AB}": "\u{00BB}",
        ]
        var s = Substring(text)
        var changed = true
        while changed, !s.isEmpty {
            changed = false
            if let first = s.first, let last = s.last, let close = pairs[first], last == close, s.count > 1 {
                s = s.dropFirst().dropLast()
                changed = true
                continue
            }
            if let last = s.last, ".,;:!?".contains(last) {
                s = s.dropLast()
                changed = true
                continue
            }
            if let last = s.last, [")", "]", ">", "}", "\"", "'", "\u{201D}", "\u{2019}", "\u{00BB}"].contains(last) {
                let open = pairs.first { $0.value == last }?.key
                let opens = open.map { o in s.filter { $0 == o }.count } ?? 0
                let closes = s.filter { $0 == last }.count
                if open == last ? closes % 2 == 1 : closes > opens {
                    s = s.dropLast()
                    changed = true
                    continue
                }
            }
            if let first = s.first,
               ["(", "[", "<", "{", "\"", "'", "\u{201C}", "\u{2018}", "\u{00AB}"].contains(first) {
                let close = pairs[first]!
                let opens = s.filter { $0 == first }.count
                let closes = s.filter { $0 == close }.count
                if close == first ? opens % 2 == 1 : opens > closes {
                    s = s.dropFirst()
                    changed = true
                    continue
                }
            }
        }
        return String(s)
    }

    /// Only an address on the web or this Mac's network.
    private static func web(_ url: URL?) -> URL? {
        guard let url,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host()?.isEmpty == false else {
            return nil
        }
        return url
    }

    /// Where the item goes in WebKit's menu, from its items' identifiers:
    /// above Search with, or, on a link, whose menu has no Search with
    /// (#2532), after Copy Link and Copy Clean Link. Nil in any other menu.
    static func place(in identifiers: [String]) -> Int? {
        if let search = identifiers.firstIndex(of: "WKMenuItemIdentifierSearchWeb") {
            return search
        }
        guard let copy = identifiers.firstIndex(of: "WKMenuItemIdentifierCopyLink") else {
            return nil
        }
        var at = copy + 1
        if at < identifiers.count, identifiers[at] == "SearchCopyCleanLink" {
            at += 1
        }
        return at
    }

    /// The item's name: Go to example.com/docs, cut short in the middle of
    /// a long one as Safari does, and without the scheme or a lone "/".
    static func title(for url: URL) -> String {
        var shown = url.absoluteString
        if let range = shown.range(of: "://") {
            shown = String(shown[range.upperBound...])
        }
        if shown.hasSuffix("/"), shown.dropLast().firstIndex(of: "/") == nil {
            shown.removeLast()
        }
        let limit = 40
        if shown.count > limit {
            shown = String(shown.prefix(limit / 2)) + "\u{2026}" + String(shown.suffix(limit / 2 - 1))
        }
        return "Go to \(shown)"
    }
}
