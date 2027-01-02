import WebKit

/// One new browsing context for a recent real interaction. WebKit's form
/// submission path still uses its synchronous gesture indicator; after a
/// fetch, a POST to _blank can be refused even while userActivation is active.
/// Search keeps the short-lived permission outside the page instead.
struct PopupGesture {
    private var origin: String?
    private var recorded = false
    private var time: TimeInterval = 0
    private var consumed = false
    /// Whether this interaction already handed a link to another app.
    private var handed = false
    /// The interaction was on the page itself, not in one of its frames.
    private var onPage = false
    private var input = false
    private var menu = false
    /// The interaction was the middle button: a window the page opens for
    /// it goes behind, as a middle-clicked link's tab does (#1243).
    private(set) var middle = false
    // ⌘ or ⇧ was held for it (#1888). WebKit hands a window the
    // page opens over with no modifier flags, so the press says.
    private(set) var command = false
    private(set) var shift = false
    /// The window this interaction grants goes behind: for the middle
    /// button or ⌘, as a link's tab would, unless ⇧ brings it forward.
    var behind: Bool { (middle || command) && !shift }
    /// A key was held: not a plain click.
    var held: Bool { command || shift }
    /// The interaction was a press of the mouse, not a key or a menu, and
    /// the link it was on, if any (see PopUnders).
    private(set) var pointer = false
    private(set) var link: URL?
    /// The press was on a button the page shows as one, with words on it:
    /// what it opens is what was asked for (see PopUnders).
    private(set) var control = false
    /// Which interaction this is, kept across clear(), and the tab the
    /// page's own window for it became (see opened(_:) and claim()).
    private var serial = 0
    private var made: (serial: Int, tab: UUID)?

    mutating func record(origin: String?, kind: String, mainFrame: Bool = false, command: Bool = false, shift: Bool = false,
                         pointer: Bool = false, link: URL? = nil, control: Bool = false,
                         now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // A press of the middle button is an input like any other; it only
        // says where the window it grants goes.
        let pressedMiddle = kind == "middle"
        let kind = pressedMiddle ? "input" : kind
        // Click and contextmenu follow mousedown (or keyboard activation). They must not
        // grant a second window after the first event already opened one,
        // even when the button was held for most of the activation window.
        if kind != "input", input, self.origin == origin, now >= time, now - time <= 5 {
            if kind == "menu" { menu = true; self.pointer = false; self.control = false }
            if self.link == nil { self.link = link }
            return
        }
        self.origin = origin
        serial += 1
        recorded = true
        time = now
        consumed = false
        handed = false
        onPage = mainFrame
        input = kind != "click"
        menu = kind == "menu"
        middle = pressedMiddle
        self.command = command
        self.shift = shift
        self.pointer = pointer && kind != "menu"
        self.link = link
        self.control = control && self.pointer
    }

    mutating func take(origin: String?, mainFrame: Bool = false, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        // Activation in an iframe also activates its top-level document.
        // It does not activate an unrelated third-party sibling frame.
        // Opaque origins have no tuple to compare. They can activate the
        // top-level document, never another opaque (or named) subframe.
        guard recorded, (mainFrame || (origin != nil && self.origin == origin)),
              !consumed, now >= time, now - time <= 5 else { return false }
        consumed = true
        return true
    }

    /// Whether a refused window came from an interaction that already
    /// had its one: a second window for the same click, or a page's own
    /// beside the tab Search opened for a ⌘-click (see claim()). That one
    /// is the duplicate one click must not make, not a pop-up to offer.
    func spent(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        recorded && consumed && now >= time && now - time <= 5
    }

    /// Whether the page had a real click or key within the activation
    /// window, without spending it: pointer lock asks for one (see
    /// PointerLock) but opens nothing.
    func recent(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        recorded && now >= time && now - time <= 5
    }

    /// A link for another app (ms-excel:, zoommtg:…) asked for by a frame of
    /// another site, right after a real click or key in that very frame:
    /// Excel and Word for the web, in their officeapps.live.com frame on a
    /// SharePoint page, hand "Open in Desktop App" over this way, from a
    /// script a moment after the click (idea 1215). Or right after one on
    /// the page itself: OneDrive's own Open in app, on its page, has Word's
    /// frame of another site hand the link over (idea 1315). Never after a
    /// click in another of the page's frames. Once per interaction, and
    /// apart from the one window it grants (take()).
    mutating func takeHandOff(origin: String?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard recorded, origin != nil, self.origin == origin || onPage,
              !handed, now >= time, now - time <= 5 else { return false }
        handed = true
        return true
    }

    mutating func clear() {
        let serial = serial
        self = PopupGesture()
        self.serial = serial
    }

    /// The window take() just granted became this tab.
    mutating func opened(_ tab: UUID) {
        made = (serial, tab)
    }

    /// A tab Search opens itself for a click — ⌘-click, the middle button.
    /// One click makes one tab: a page that also calls window.open from the
    /// same click (Gmail's links do, beside their own target=_blank) gets no
    /// second one, whichever comes first. Returns the tab the page's window
    /// already became for this interaction, if it came first; otherwise the
    /// interaction is spent, so a window.open after this is refused.
    mutating func claim(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> UUID? {
        guard recorded, now >= time, now - time <= 5 else { return nil }
        if consumed, let made, made.serial == serial { return made.tab }
        consumed = true
        return nil
    }

    /// A native menu can remain open beyond the activation window. Keep the
    /// recorded frame and one-use limit when its action finally reaches WebKit.
    mutating func menuClosed(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard menu else { return }
        menu = false
        guard recorded, !consumed, now >= time else { return }
        time = now
    }

    /// Whether a main-frame navigation leaves the page's document, which
    /// takes the interaction with it. A jump to a #fragment of the same
    /// address stays in the document, as in Safari and Chrome: a page that
    /// sets location.hash on a click and then opens its sign-in window had
    /// the window refused (idea 1200, Teams' "sign in again" banner did
    /// nothing). A reload or a POST to the same address is a new document.
    nonisolated static func leavesDocument(to url: URL?, from current: URL?, reload: Bool, method: String?) -> Bool {
        guard !reload, (method ?? "GET").uppercased() == "GET",
              let url, let current, url.fragment != nil else { return true }
        func bare(_ u: URL) -> String? {
            var parts = URLComponents(url: u, resolvingAgainstBaseURL: false)
            parts?.fragment = nil
            return parts?.string
        }
        guard let to = bare(url), let from = bare(current) else { return true }
        return to != from
    }

    static func origin(_ info: WKFrameInfo) -> String? {
        let origin = info.securityOrigin
        if let key = originKey(scheme: origin.protocol, host: origin.host, port: origin.port) { return key }
        // A sandboxed frame has an opaque origin: no tuple, so its own click
        // never matched the link it was on, and every target=_blank link in
        // it did nothing (answers some AI chats draw in a sandbox). It is
        // keyed by its own document instead, never matching a frame with a
        // tuple, nor an opaque top-level page (that one goes by mainFrame).
        guard !info.isMainFrame, let url = info.request.url?.absoluteString, !url.isEmpty else { return nil }
        return "opaque " + url
    }

    static func originKey(scheme: String, host: String, port: Int) -> String? {
        guard !scheme.isEmpty, !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(port)"
    }
}

/// Only the isolated Search world has this handler. Website code cannot
/// call it or replace its listener; dispatched events do not grant windows.
final class PopupGestureRelay: NSObject, WKScriptMessageHandler {
    static let name = "officePopupGesture"

    static let script = """
    (() => {
      const keys = new Set();
      const roles = ['button', 'link', 'menuitem', 'option'];
      // Drawn for a person to see: faint is as good as hidden.
      function shown(n) {
        if (!n.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return false;
        let ink = 1;
        for (let p = n; p; p = p.parentElement || p.getRootNode().host) ink *= Number(getComputedStyle(p).opacity);
        return ink >= 0.3;
      }
      // The press is inside its own box, the size of a button: not on a sheet
      // of glass, its own or a child's, laid over the page.
      function under(e, n) {
        const b = n.getBoundingClientRect();
        return b.width * b.height <= 90000 && e.clientX >= b.left - 1 && e.clientX <= b.right + 1
          && e.clientY >= b.top - 1 && e.clientY <= b.bottom + 1 && shown(n);
      }
      // Letters of a size and a colour that can be read.
      function inked(n) {
        const s = getComputedStyle(n), fill = s.webkitTextFillColor || s.color;
        const clear = /^rgba\\(.*,\\s*([\\d.]+)\\)$/.exec(fill) || /\\/\\s*([\\d.]+)\\)$/.exec(fill);
        const drawn = (s.webkitBackgroundClip || s.backgroundClip || '').includes('text');
        return parseFloat(s.fontSize) >= 8 && (drawn || !clear || Number(clear[1]) >= 0.3);
      }
      // Words, or a named picture, that show within the control, through a
      // component's slots; not words kept for screen readers.
      function reads(n, control, budget) {
        if (budget.left-- <= 0) return false;
        const within = (r) => {
          const b = control.getBoundingClientRect();
          return r.width >= 2 && r.height >= 6 && r.right > b.left && r.left < b.right && r.bottom > b.top && r.top < b.bottom;
        };
        if (n.nodeType === 3) {
          const on = n.parentElement || n.getRootNode().host;
          if (!n.data.trim() || !on || !shown(on) || !inked(on)) return false;
          const range = document.createRange();
          range.selectNodeContents(n);
          return [...range.getClientRects()].some(within);
        }
        if (n.nodeType !== 1) return false;
        const box = n.getBoundingClientRect();
        if ((box.width <= 2 || box.height <= 2) && !['visible', ''].includes(getComputedStyle(n).overflowX)) return false;
        if (n.localName === 'img') return !!n.alt.trim() && n.naturalWidth !== 1 && within(box) && shown(n);
        const given = n.localName === 'slot' ? n.assignedNodes({ flatten: true }) : [];
        const inside = given.length ? given : n.shadowRoot ? n.shadowRoot.childNodes : n.childNodes;
        return [...inside].some((k) => reads(k, control, budget));
      }
      // What was pressed, when it isn't a link to another page. Read on the
      // press itself, before the page's own listeners run.
      function pressed(e, href) {
        const path = e.composedPath().filter((n) => n.nodeType === 1);
        const here = location.href.split('#')[0];
        // href="#" and javascript: are a button's, not a link's.
        if (href && !/^javascript:/i.test(href) && !(href.includes('#') && href.split('#')[0] === here)) {
          return { button: false, href: '' };
        }
        let to = '';
        // An address written out as the thing to press, as Gmail's
        // "Go to link:" is.
        const words = path[0] && path[0].childElementCount === 0 ? (path[0].textContent || '').trim() : '';
        if (words.length < 2000 && /^https?:\\/\\/[^\\s\\/]+\\S*$/i.test(words)) to = words;
        else if (/^www\\.[^\\s\\/]+\\S*$/i.test(words) && words.length < 2000) to = 'https://' + words;
        if (to && !(under(e, path[0]) && reads(path[0], path[0], { left: 20 }))) to = '';
        const control = path.find((n) => {
          const tag = n.localName;
          return tag === 'button' || tag === 'a' || (tag === 'input' && ['submit', 'button', 'image'].includes(n.type))
            || roles.includes((n.getAttribute('role') || '').toLowerCase());
        });
        if (!control) return { button: false, href: to };
        const seen = under(e, control) && (control.localName === 'input'
          ? !!(control.value || control.alt || '').trim() && inked(control) : reads(control, control, { left: 400 }));
        if (!to && seen && control.form && ['submit', 'image'].includes(control.type)) {
          const into = control.getAttribute('formtarget') || control.form.getAttribute('target') || '';
          if (into && into !== '_self' && typeof control.formAction === 'string') to = control.formAction;
        }
        // Nor a player's own button, over its video or its frame.
        const player = [...document.querySelectorAll('video, iframe, embed, object')].some((v) => {
          const b = v.getBoundingClientRect();
          return b.width > 0 && b.height > 0 && e.clientX >= b.left && e.clientX <= b.right
            && e.clientY >= b.top && e.clientY <= b.bottom;
        });
        return { button: seen && !player, href: to };
      }
      function note(e) {
        if (!e.isTrusted) return;
        if (e.type === 'keydown' && (e.key === 'Escape' ||
            ['Shift', 'Control', 'Alt', 'Meta'].includes(e.key))) return;
        if (e.type === 'keydown') keys.add(e.code || e.key);
        if (e.repeat) return;
        // Enter can produce trusted clicks while held; those clicks have no
        // repeat flag. The initial keydown already supplied their one grant.
        if (e.type === 'click' && e.detail === 0 && keys.size) return;
        // And the keys held for it, which say where its window goes (#1888);
        // for a press of the mouse, '+mouse' and the link it was on, if any
        // (see PopUnders), after a line break.
        // A click Enter or Space makes on a focused link or button has no
        // count of presses (detail 0): a key's, not the mouse's.
        const mouse = e.type === 'mousedown' || e.type === 'contextmenu' || (e.type === 'click' && e.detail > 0);
        let href = '';
        if (mouse || e.key === 'Enter') {
          for (const el of (typeof e.composedPath === 'function' ? e.composedPath() : [])) {
            const tag = el.tagName ? el.tagName.toLowerCase() : '';
            if (tag !== 'a' && tag !== 'area') continue;
            try { href = typeof el.href === 'string' ? el.href : new URL(el.href.baseVal, el.baseURI).href; } catch (x) {}
            break;
          }
        }
        // A button, or what the page uses as one, says so with '+button', and
        // names where its form goes or the address it shows (see PopUnders).
        let button = false;
        if (mouse && e.type !== 'contextmenu') {
          try {
            const on = pressed(e, href);
            button = on.button;
            if (on.href) href = on.href;
          } catch (x) {}
        }
        // A menu can open the link in another browser. Never offer an
        // address cut off at the relay's limit.
        if (e.type === 'contextmenu' && href.length > 2000) href = '';
        window.webkit.messageHandlers.officePopupGesture.postMessage(
          (e.type === 'click' ? 'click' : e.type === 'contextmenu' ? 'menu'
            : e.type === 'mousedown' && e.button === 1 ? 'middle' : 'input')
          + (e.metaKey ? '+cmd' : '') + (e.shiftKey ? '+shift' : '') + (mouse ? '+mouse' : '')
          + (button ? '+button' : '')
          + (href ? '\\n' + href.slice(0, 2000) : ''));
      }
      addEventListener('mousedown', note, true);
      addEventListener('keydown', note, true);
      addEventListener('click', note, true);
      addEventListener('contextmenu', note, true);
      addEventListener('keyup', e => { if (e.isTrusted) keys.delete(e.code || e.key); }, true);
      addEventListener('blur', e => { if (e.isTrusted && e.target === window) keys.clear(); }, true);
    })();
    """

    @MainActor static func install(on controller: WKUserContentController) {
        controller.add(PopupGestureRelay(), contentWorld: Web.world, name: name)
    }

    @MainActor static var userScript: WKUserScript {
        WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Web.world)
    }

    // Extension pages share a controller, so its most recently installed
    // relay must route by the message's view, not by the tab that made it.
    @MainActor static func tab(for webView: WKWebView) -> Tab? {
        (webView.navigationDelegate as? Browser)?.popupTab(for: webView)
    }

    /// "input", or "input+cmd+shift" with the keys held (#1888), "+mouse"
    /// for a press of the mouse, "+button" for one on a button, and the link
    /// it was on after a line break.
    nonisolated static func read(_ body: String) -> (kind: String, command: Bool, shift: Bool, mouse: Bool, button: Bool, link: URL?)? {
        let lines = body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = (lines.first.map(String.init) ?? "").split(separator: "+").map(String.init)
        guard let kind = parts.first, ["input", "middle", "click", "menu"].contains(kind),
              Set(parts.dropFirst()).isSubset(of: ["cmd", "shift", "mouse", "button"]) else { return nil }
        let link = lines.count > 1 ? URL(string: String(lines[1])) : nil
        return (kind, parts.contains("cmd"), parts.contains("shift"), parts.contains("mouse"), parts.contains("button"), link)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? String, let press = Self.read(body) else { return }
        MainActor.assumeIsolated {
            guard let webView = message.webView, let tab = Self.tab(for: webView) else { return }
            if press.kind == "menu", let page = webView as? PageView {
                page.menuLink = Shared.prefs.offersOtherBrowsers ? press.link.map { ($0, Date()) } : nil
            }
            tab.popupGesture.record(origin: PopupGesture.origin(message.frameInfo), kind: press.kind,
                                     mainFrame: message.frameInfo.isMainFrame,
                                     command: press.command, shift: press.shift,
                                     pointer: press.mouse, link: press.link, control: press.button)
        }
    }
}
