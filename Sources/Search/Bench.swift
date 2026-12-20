import AppKit
import AuthenticationServices
import Combine
import LocalAuthentication
import Security
import SwiftUI
import WebKit

// A way for a script on this Mac to drive the browser you already have open,
// in tabs of its own, without ever taking the window from you.
//
// Off unless switched on in Settings › About › Developer. On, the app listens on a Unix
// socket in its own folder — readable by this user and nobody else, and the
// other end is checked for the same uid before a word is read. One JSON
// object per line in, one per line out, one request per connection. The
// tabs it opens sit at the end of your row with a flask on them, are never
// selected on your behalf, never enter the session or the history, and go
// when the script says so. `./bench` at the root of the repository speaks
// this protocol from the shell.
//
// Pages a script has opened but you are not looking at live in a window of
// their own, off every screen: WebKit lays out and paints a page only when
// it has a size and a window, and a snapshot of a page that has neither is
// a snapshot of nothing.

@MainActor
final class Bench {
    /// The bookmark button's list held off screen for `dropdown popover`.
    static var dropdownHeld: NSViewController?
    /// The icons opened over the page held open while the pointer is
    /// elsewhere, for `icons` with "opened": a probe has no pointer on the
    /// column, and the fold would take the titles back in a moment.
    static var iconsHeld = false
    static var dropdownMade: (ms: Double, rows: Int) = (0, 0)

    static let shared = Bench()
    /// The column's edge held at a width by "edgetime", or let go (nil).
    static let edgeHeld = Notification.Name("search.bench.edgeHeld")
    private var awake: NSObjectProtocol?

    private weak var browser: Browser?
    private var listener: Int32 = -1
    private var accepting: DispatchSourceRead?
    private var clients: [Int32: Client] = [:]

    /// Where the socket is. Beside the session file, so a test run's bench is
    /// as separate from the real one as everything else it keeps.
    static var socket: URL {
        Store.file("bench.sock")
    }

    /// True while something is listening.
    private(set) var running = false
    private(set) var token: String?

    /// How many times each view that counts itself was built ("hoversweep").
    /// Test runs only; anywhere else counting is one check of a constant.
    private static let counting = Store.testing
    static var bodies: [String: Int] = [:]
    /// How many covers the last ⌘S laid over what a page had yet to draw
    /// (see Browser.cover).
    static var foldCovers = 0
    /// "icloudpair": Sync with iCloud over a stand-in, test runs only.
    static var pair: (sync: ICloudSync, engine: ICloudFolderEngine)?

    /// See the bench's `caret`.
    static func caret(_ editor: NSTextView, in field: NSTextField) -> [String: Any] {
        guard let window = field.window else {
            return ["error": "no window"]
        }
        func box(_ r: CGRect) -> [Double] {
            [r.minX, r.minY, r.maxX, r.maxY].map { Double($0) }
        }
        func inWindow(_ range: NSRange) -> CGRect {
            window.convertFromScreen(editor.firstRect(forCharacterRange: range, actualRange: nil))
        }
        var seen = field.convert(field.visibleRect, to: nil)
        if let clip = editor.superview as? NSClipView {
            seen = seen.intersection(clip.convert(clip.bounds, to: nil))
        }
        let length = (editor.string as NSString).length
        let selected = editor.selectedRange()
        let caret = inWindow(NSRange(location: selected.upperBound, length: 0))
        let last = length > 0 ? inWindow(NSRange(location: length - 1, length: 1)) : .zero
        return [
            "text": editor.string,
            "selected": [selected.location, selected.length],
            "class": String(describing: type(of: field)),
            "seen": box(seen),
            "caret": box(caret),
            "last": box(last),
            "field": box(field.convert(field.bounds, to: nil)),
            "clip": (editor.superview as? NSClipView).map { box($0.convert($0.bounds, to: nil)) } ?? [],
            "editor": box(editor.convert(editor.bounds, to: nil)),
            "inset": [
                Double(editor.textContainerInset.width),
                Double(editor.textContainer?.lineFragmentPadding ?? 0),
            ],
        ]
    }
    static func count(_ name: String) {
        if counting {
            bodies[name, default: 0] += 1
        }
    }
    /// What each window's bookmarks bar has no room for, as last laid out:
    /// what its » lists. For "bar".
    static var barHidden: [ObjectIdentifier: [Bookmark.ID]] = [:]
    /// Where each on a bar was laid out, from the window's top left.
    static var barFrames: [Bookmark.ID: CGRect] = [:]
    static func barLaid(_ id: Bookmark.ID, _ frame: CGRect) {
        if counting {
            barFrames[id] = frame
        }
    }
    static func barHides(_ browser: Browser, _ hidden: [Bookmark]) {
        if counting {
            barHidden[ObjectIdentifier(browser)] = hidden.map(\.id)
        }
    }
    /// Each row in the column's own answer to the pointer coming and going,
    /// the very one its onHover gives (SideRow), for "hoversweep". Counted,
    /// since a row built anew can appear before the one it replaces has
    /// gone: the last to appear answers, until the last one goes.
    static var hoverRows: [Tab.ID: (Bool) -> Void] = [:]
    /// Page views the bench keeps hold of after their tab let them go, for
    /// "holdpage" (Tests/closed_process.py).
    static var heldPages: [PageView] = []
    private static var hoverRowsShown: [Tab.ID: Int] = [:]
    static func rowAppeared(_ id: Tab.ID, hover: @escaping (Bool) -> Void) {
        guard counting else {
            return
        }
        hoverRows[id] = hover
        hoverRowsShown[id, default: 0] += 1
    }
    /// Each tab across the top's own answer to the pointer, as `hoverRows`
    /// is the column's (TabBarCrossTests). Test runs only.
    static var hoverPills: [Tab.ID: (Bool) -> Void] = [:]
    static func pillAppeared(_ id: Tab.ID, hover: @escaping (Bool) -> Void) {
        guard counting else {
            return
        }
        hoverPills[id] = hover
    }
    static func pillDisappeared(_ id: Tab.ID) {
        guard counting else {
            return
        }
        hoverPills[id] = nil
    }
    static func rowDisappeared(_ id: Tab.ID) {
        guard counting else {
            return
        }
        hoverRowsShown[id, default: 1] -= 1
        if hoverRowsShown[id] == 0 {
            hoverRows[id] = nil
            hoverRowsShown[id] = nil
        }
    }

    /// The key code of a letter on a US keyboard, which is what WebKit reads
    /// alongside the characters; anything else goes as the space bar's.
    static func keyCode(for character: Character) -> UInt16 {
        let codes: [Character: UInt16] = [
            "a": 0,
            "s": 1,
            "d": 2,
            "f": 3,
            "h": 4,
            "g": 5,
            "z": 6,
            "x": 7,
            "c": 8,
            "v": 9,
            "b": 11,
            "q": 12,
            "w": 13,
            "e": 14,
            "r": 15,
            "y": 16,
            "t": 17,
            "o": 31,
            "u": 32,
            "i": 34,
            "p": 35,
            "l": 37,
            "j": 38,
            "k": 40,
            "n": 45,
            "m": 46,
        ]
        return codes[Character(character.lowercased())] ?? 49
    }

    /// Where the traffic lights are: each one's left edge and its centre's
    /// height from the top, in the window's points.
    static func lights(of window: NSWindow) -> [[Int]] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { type in
            guard let button = window.standardWindowButton(type) else {
                return nil
            }
            let frame = button.convert(button.bounds, to: nil)
            return [Int(frame.minX.rounded()), Int((window.frame.height - frame.midY).rounded())]
        }
    }

    /// Search's own window buttons in full screen (FullScreenLights): each
    /// button's left edge and middle from the window's top-left, as `lights`
    /// gives macOS's, and whether it takes a click. None unless Settings asks
    /// for them and the window is in full screen, which a probe tells it with
    /// `ui fullscreen`.
    static func ownLights(of window: NSWindow) -> [[[String: Any]]] {
        func rows(in view: NSView) -> [FullScreenLights.Row] {
            (view as? FullScreenLights.Row).map { [$0] } ?? view.subviews.flatMap(rows(in:))
        }
        guard let content = window.contentView else {
            return []
        }
        return rows(in: content).filter { !$0.isHiddenOrHasHiddenAncestor }.map { row in
            row.buttons.map { button in
                let frame = button.convert(button.bounds, to: nil)
                return [
                    "x": Int(frame.minX.rounded()),
                    "y": Int((window.frame.height - frame.midY).rounded()),
                    "enabled": button.isEnabled,
                ]
            }
        }
    }

    // MARK: - who switched it on

    /// Whether the bench was switched on in Settings, by you. The setting
    /// itself lives in the defaults, which any program you run can write; on
    /// its own it opens nothing. The switch also leaves a mark in the
    /// keychain — its data protection half, where only apps signed as Search
    /// with its profile can read or write, under the app's own access group —
    /// and without the mark the setting is put back to off at launch, with a
    /// word about it. Test runs keep the setting alone: their worlds hold
    /// nothing of yours, and scripts set them up with a defaults write.
    @MainActor
    enum Consent {
        private static let mark = SwitchMark(service: "com.officecommun.search.bench")
        static var given: Bool {
            mark.given
        }
        static func grant() {
            mark.grant()
        }
        static func revoke() {
            mark.revoke()
        }
    }

    // MARK: - starting and stopping

    func start(for browser: Browser) {
        guard !running else {
            return
        }
        let token = Store.testing ? nil : Bench.makeToken()
        guard Store.testing || token != nil else {
            return
        }
        self.browser = browser
        if Store.testing {
            Bench.watchScreens()
        }
        // Nor App Nap, which a test run behind other windows falls into.
        if Store.testing, !Store.measuring, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Bench")
        }
        let path = Bench.socket.path
        try? FileManager.default.createDirectory(
            at: Bench.socket.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        unlink(path)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            return
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < room else {
            close(fd)
            return
        }
        withUnsafeMutablePointer(to: &address.sun_path) { sun in
            sun.withMemoryRebound(to: CChar.self, capacity: room) { bytes in
                _ = strlcpy(bytes, path, room)
            }
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            close(fd)
            unlink(path)
            return
        }
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.accept() }
        accepting = source
        listener = fd
        self.token = token
        running = true
        source.resume()
    }

    func stop() {
        guard running else {
            return
        }
        token = nil
        accepting?.cancel()
        accepting = nil
        close(listener)
        listener = -1
        unlink(Bench.socket.path)
        clients.values.forEach { $0.drop() }
        clients = [:]
        running = false
        Bench.unwatchScreens()
        // The tabs a script left open go with it.
        if let browser {
            for tab in browser.tabs where tab.bench && !tab.agent {
                browser.close(tab)
            }
        }
    }

    private func accept() {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else {
            return
        }
        // Only this user. The file mode already says so; this says it again,
        // for the day the folder's permissions are not what they were.
        var uid = uid_t(0)
        var gid = gid_t(0)
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            close(fd)
            return
        }
        let client = Client(fd: fd) { [weak self] request, answer in
            self?.handle(request, answer)
        } gone: { [weak self] fd in
            self?.clients[fd] = nil
        }
        clients[fd] = client
    }

    // MARK: - one connection

    /// Reads until a newline, hands the line up, writes the answer, closes.
    private final class Client {
        let fd: Int32
        private var bytes = Data()
        private let source: DispatchSourceRead
        private let handle: ([String: Any], @escaping ([String: Any]) -> Void) -> Void
        private let gone: (Int32) -> Void
        private var answered = false

        init(
            fd: Int32,
            handle: @escaping ([String: Any], @escaping ([String: Any]) -> Void) -> Void,
            gone: @escaping (Int32) -> Void
        ) {
            self.fd = fd
            self.handle = handle
            self.gone = gone
            fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
            source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
            source.setEventHandler { [weak self] in self?.read() }
            source.resume()
        }

        private func read() {
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count <= 0 {
                if count == 0 || errno != EAGAIN {
                    drop()
                }
                return
            }
            bytes.append(contentsOf: chunk[0..<count])
            // A line that never ends is not a request.
            if bytes.count > 4_000_000 {
                say(["error": "request too long"])
                return
            }
            guard let newline = bytes.firstIndex(of: 0x0A) else {
                return
            }
            let line = bytes[bytes.startIndex..<newline]
            bytes = Data()
            source.cancel()
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                say(["error": "not a JSON object"])
                return
            }
            handle(json) { [weak self] answer in self?.say(answer) }
        }

        private func say(_ answer: [String: Any]) {
            guard !answered else {
                return
            }
            answered = true
            var answer = answer
            // The socket's queue is the main one.
            let caught = MainActor.assumeIsolated { Bench.caught }
            if !caught.isEmpty {
                answer["onScreen"] = caught
            }
            var out = (try? JSONSerialization.data(withJSONObject: answer)) ??
                Data("{\"error\":\"unwritable answer\"}".utf8)
            out.append(0x0A)
            out.withUnsafeBytes { raw in
                var sent = 0
                while sent < raw.count {
                    let n = write(fd, raw.baseAddress! + sent, raw.count - sent)
                    if n <= 0 {
                        if errno == EAGAIN {
                            usleep(2000)
                            continue
                        }
                        break
                    }
                    sent += n
                }
            }
            drop()
        }

        func drop() {
            if !source.isCancelled {
                source.cancel()
            }
            close(fd)
            gone(fd)
        }
    }

    // MARK: - the commands

    /// Keep a token only while the bench is open so closing it ends access.
    static func makeToken() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return nil
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func authorized(_ request: [String: Any], token: String?, testing: Bool) -> Bool {
        if testing {
            return true
        }
        guard let token, let given = request["token"] as? String else {
            return false
        }
        // Compared in constant time: how long a wrong guess takes says
        // nothing about how much of it was right.
        let expected = Array(token.utf8), offered = Array(given.utf8)
        guard expected.count == offered.count else {
            return false
        }
        return timingsafe_bcmp(expected, offered, expected.count) == 0
    }

    private func handle(_ request: [String: Any], _ given: @escaping ([String: Any]) -> Void) {
        guard Bench.authorized(request, token: token, testing: Store.testing) else {
            given(["error": "Bench token required or expired — copy it in Settings › About › Developer"])
            return
        }
        // One answer, and always one: a page that never replies to a script
        // would otherwise hold the bench — every later command waits behind it.
        var answered = false
        let answer: ([String: Any]) -> Void = { reply in
            guard !answered else {
                return
            }
            answered = true
            given(reply)
        }
        let patience = (request["do"] as? String) == "wait" ? (request["seconds"] as? Double ?? 30) + 5 :
            (request["do"] as? String) == "import-file" ? (request["timeout"] as? Double ?? 120) : 25
        DispatchQueue.main
            .asyncAfter(deadline: .now() + patience) { answer(["error": "no answer within \(Int(patience)) s"]) }
        // --window N: the Nth window's browser, oldest first; the first
        // window's otherwise.
        let picked = (request["window"] as? Int)
            .flatMap { n in Browsers.all.indices.contains(n - 1) ? Browsers.all[n - 1] : nil }
        let live = browser.flatMap { b in Browsers.all.contains { $0 === b } ? b : nil }
        guard let browser = picked ?? live ?? Browsers.primary else {
            answer(["error": "no browser"])
            return
        }
        let verb = request["do"] as? String ?? ""

        // With pages shown (`pages on`) the app is no longer hidden: whatever
        // opens or brings back a window would put it on the screen. Refused
        // until `pages off`; listing and closing windows stay.
        if Bench.pagesShown {
            let action = request["action"] as? String ?? "list"
            if ["little", "towindow"].contains(verb) || (verb == "windows" && !["list", "close"].contains(action)) {
                answer(["error": "pages are on: run `pages off` before opening or bringing back a window"])
                return
            }
        }

        switch verb {
        case "layouts":
            // Test runs only: every frame the pages on screen take, looked at
            // every few milliseconds and after each pass of the run loop, for
            // `seconds`, each change once with when it came. With `immerse`,
            // a page's full screen is faked in or out first, as the page's own
            // word that it is going or back would (Forms.swift); nothing goes
            // full screen. How many times a change of chrome moves the page
            // (Tests/fullscreen_exit.py).
            guard Store.testing else {
                answer(["error": "layouts is for test runs"])
                return
            }
            let seconds = min(10, request["seconds"] as? Double ?? 1.5)
            let record = LayoutRecord(browser: browser)
            record.look()
            if let on = request["immerse"] as? Bool {
                guard let tab = request["id"] == nil ? browser.active : find(request, in: browser)
                else {
                    answer(missing(request))
                    return
                }
                tab.immersed = on
            }
            record.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                record.stop()
                answer(["layouts": record.seen])
            }

        case "pointerlock":
            // WebKit's question whether a page may have the pointer, asked as
            // WebKit asks it (PointerLock): a hidden probe's page is never
            // focused, so WebKit refuses it before Search is asked at all.
            // The page's own click, and so the gesture, are real (tap).
            guard Store.testing else {
                answer(["error": "pointerlock is for test runs"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            browser.askedForPointerLock(tab.web) { given in
                answer(["given": given, "answered": PointerLock.shared.answered])
            }

        case "copyaddress":
            // Copy Address (⇧⌘C) on the tab in front, onto a pasteboard of
            // the bench's own, never the Mac's; what it holds then.
            let board = NSPasteboard(name: NSPasteboard.Name("search.bench.address"))
            board.clearContents()
            browser.copyAddress(to: board)
            answer(["copied": board.string(forType: .string) ?? ""])

        case "tabs":
            // A private tab is nobody's business but yours: a test run has none
            // of yours, so there every tab is listed.
            answer(["tabs": browser.tabs.filter { Store.testing || !$0.shy }.map(describe)])

        case "open":
            guard let url = (request["url"] as? String).flatMap(Address.url(from:)) else {
                answer(["error": "open needs a url"])
                return
            }
            // private: a private tab, on a SEARCH_PROBE run only.
            let shy = request["private"] as? Bool == true
            guard !shy || Store.testing else {
                answer(["error": "open private only works on a --test run"])
                return
            }
            let tab = browser.benchOpen(url, shy: shy)
            // "room": false, left out of every window, as a tab you aren't
            // looking at is: not laid out, and loading in its turn (LoadTurns).
            if request["room"] as? Bool != false {
                house(tab)
            }
            answer(describe(tab))

        case "cookies":
            // A test run's own store: each cookie's name, where it goes and
            // how it was set — never its value, only how long it is.
            guard Store.testing else {
                answer(["error": "cookies is for test runs"])
                return
            }
            let store = browser.tabs.first?.web.configuration.websiteDataStore ?? Store.websites
            Task { @MainActor in
                let all = await store.httpCookieStore.allCookies()
                answer(["cookies": all.map { c -> [String: Any] in
                    [
                        "name": c.name,
                        "domain": c.domain,
                        "path": c.path,
                        "secure": c.isSecure,
                        "httpOnly": c.isHTTPOnly,
                        "session": c.isSessionOnly,
                        "sameSite": c.sameSitePolicy?.rawValue ?? "",
                        "expires": c.expiresDate?.timeIntervalSince1970 ?? 0,
                        "length": c.value.count,
                    ]
                }])
            }

        case "go":
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            guard let url = (request["url"] as? String).flatMap(Address.url(from:)) else {
                answer(["error": "go needs a url"])
                return
            }
            tab.go(to: url)
            answer(describe(tab))

        case "close":
            if (request["id"] as? String) == "all" {
                let mine = browser.tabs.filter { $0.bench && !$0.agent }
                mine.forEach { browser.close($0) }
                answer(["closed": mine.count])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            guard tab.bench else {
                answer(["error": "not a bench tab — only tabs the bench opened can be closed from here"])
                return
            }
            browser.close(tab)
            answer(["closed": 1])

        case "wait":
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let limit = Date().addingTimeInterval(request["seconds"] as? Double ?? 20)
            wait(for: tab, until: limit, answer)

        case "notches":
            // A mouse wheel's notches on a tab's page, as a wheel that steps
            // in lines sends them, and where the page was every 4 ms from
            // the first: the positions it went through say whether a notch
            // jumped or glided (WheelGlide). "smooth" sets the switch first.
            // Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "notches only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser), let web = tab.built else {
                answer(missing(request))
                return
            }
            if let on = request["smooth"] as? Bool {
                WheelGlide.on = on
            }
            let notches = request["notches"] as? Int ?? 3
            let gap = (request["gap"] as? Double ?? 250) / 1000
            let lines = request["lines"] as? Double ?? -1
            let probe = request["probe"] as? String ?? "scrollY"
            // The page's middle, in the window. A hidden probe's window is on
            // no screen, so the notch carries the place as the window's own
            // point, which is how WebKit reads an event from no window.
            let middle = web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil)
            func notch() -> NSEvent? {
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .line,
                    wheelCount: 1,
                    wheel1: 0,
                    wheel2: 0,
                    wheel3: 0
                )
                else {
                    return nil
                }
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
                cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: lines)
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(lines.rounded()))
                let height = NSScreen.screens.first?.frame.height ?? 0
                cg.location = CGPoint(x: middle.x, y: height - middle.y)
                return NSEvent(cgEvent: cg)
            }
            let start = CACurrentMediaTime()
            var seen: [[Int]] = []
            let look = Timer(timeInterval: 0.004, repeats: true) { _ in
                let t = Int((CACurrentMediaTime() - start) * 1000)
                web.evaluateJavaScript(probe) { value, _ in
                    let y = (value as? NSNumber)?.intValue ?? -1
                    if seen.last?[1] != y {
                        seen.append([t, y])
                    }
                }
            }
            RunLoop.main.add(look, forMode: .common)
            for n in 0..<notches {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 + Double(n) * gap) {
                    if let e = notch() {
                        web.scrollWheel(with: e)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 + Double(notches) * gap + 0.6) {
                look.invalidate()
                // Steps of a notch: positions it went through before the next.
                answer(["positions": seen, "last": seen.last?[1] ?? -1, "smooth": WheelGlide.on])
            }

        case "pause-capture":
            // A tab's camera or microphone mark pressed, or its menu item
            // chosen (CaptureSign.swift): "device" camera or microphone,
            // "paused" true or false. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "pause-capture only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let paused = request["paused"] as? Bool ?? true
            switch request["device"] as? String {
            case "camera":
                tab.pauseCamera(paused)
            case "microphone":
                tab.pauseMicrophone(paused)
            default:
                answer(["error": "pause-capture needs a device: camera or microphone"])
                return
            }
            answer(["ok": true])

        case "mute":
            // The tab's speaker turned off, as its button would: for probes,
            // whose media must never be heard. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "mute only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            if !tab.muted {
                tab.toggleMute()
            }
            answer(["muted": tab.muted])

        case "sleep":
            // Now rather than after half an hour, but past every other check
            // a tab has to clear — the answer says which one kept it awake.
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            // With "hand", as Put to Sleep asks: a pin on screen's space too (#1900).
            browser.sleep(tab, byHand: request["hand"] as? Bool == true) { said in
                answer([
                    "said": said,
                    "asleep": tab.asleep,
                ])
            }

        case "reload":
            // Every tab the bench opened, reloaded at once, as a run of ⌘R
            // over many tabs would. Test runs only.
            guard Store.testing else {
                answer(["error": "reload is for test runs"])
                return
            }
            let mine = browser.tabs.filter(\.bench)
            mine.forEach { $0.reload() }
            answer(["reloaded": mine.count])

        case "turns":
            // Pages out of sight loading in their turn, and waiting for one
            // (LoadTurns), beside the tabs whose pages say they are loading.
            answer([
                "at": LoadTurns.at,
                "inTurn": LoadTurns.shared.loadingCount,
                "waiting": LoadTurns.shared.waitingCount,
                "loading": browser.tabs.filter(\.loading).count,
                "webLoading": browser.tabs.filter { $0.built?.isLoading == true }.count,
            ])

        case "passes":
            // Each pass of the main run loop for "seconds", with the column's
            // rows, the column and the window drawn again in it, and how many
            // times the window (Browser) and its tabs said they changed: what
            // pages loading in the tabs cost the window. "swipe": DX points
            // over the column, a frame apart, "after" seconds in. Test runs only.
            guard Store.testing else {
                answer(["error": "passes is for test runs"])
                return
            }
            let seconds = request["seconds"] as? Double ?? 3
            let start = CFAbsoluteTimeGetCurrent()
            var told: [Double] = []
            var tabsTold = 0
            var watching: [AnyCancellable] = [browser.objectWillChange.sink { _ in
                told.append(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded())
            }]
            for tab in browser.tabs {
                watching.append(tab.objectWillChange.sink { _ in tabsTold += 1 })
            }
            Bench.bodies = [:]
            var drawn: [String: Int] = [:]
            var woke: CFAbsoluteTime = 0
            // The main thread's own time on a processor in each pass: far
            // under the pass's length, it was ready but kept waiting.
            var wokeCPU: UInt64 = 0
            var passes: [[String: Any]] = []
            let wake = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.afterWaiting.rawValue,
                true,
                CFIndex.min
            ) { _, _ in
                woke = CFAbsoluteTimeGetCurrent()
                wokeCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            }
            let rest = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.beforeWaiting.rawValue,
                true,
                CFIndex.max
            ) { _, _ in
                let now = CFAbsoluteTimeGetCurrent()
                let began = woke > 0 ? woke : start
                let cpu = wokeCPU > 0 ? Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - wokeCPU) / 1e6 : 0
                wokeCPU = 0
                var pass: [String: Any] = [
                    "at": ((began - start) * 1000).rounded(),
                    "ms": ((now - began) * 10000).rounded() / 10,
                    "cpu": (cpu * 10).rounded() / 10,
                ]
                for (name, n) in Bench.bodies where n != drawn[name, default: 0] {
                    pass[name] = n - drawn[name, default: 0]
                }
                drawn = Bench.bodies
                passes.append(pass)
                woke = 0
            }
            let observers = [wake, rest].compactMap { $0 }
            for observer in observers {
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            }
            if let dx = request["swipe"] as? Double {
                func step(_ n: Int) {
                    if n == 0 {
                        SpaceSwipe.shared.start(for: browser)
                        SpaceSwipe.shared.began()
                    }
                    guard n < 12 else {
                        SpaceSwipe.shared.ended()
                        return
                    }
                    SpaceSwipe.shared.moved(along: dx / 12)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 120) { step(n + 1) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + (request["after"] as? Double ?? 0.5)) { step(0) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                for observer in observers {
                    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
                }
                watching.removeAll()
                answer([
                    "passes": passes,
                    "browserTold": told,
                    "tabsTold": tabsTold,
                    "loading": browser.tabs.filter(\.loading).count,
                    "turns": LoadTurns.at,
                ])
            }

        case "tiles":
            // A new tab's site tiles (HomeTiles.swift), through what the
            // tiles themselves call: list, add, edit, move, remove, open,
            // drawn. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "tiles only works on a --test run"])
                return
            }
            let marks = browser.bookmarks
            func list() -> [[String: Any]] {
                marks.tiles.map {
                    [
                        "id": $0.id.uuidString,
                        "name": $0.title,
                        "label": HomeTiles.label($0),
                        "url": $0.url ?? "",
                        "shown": $0.address.map(TileAddress.shown) ?? "",
                        "icon": Favicons.shared.cached(for: $0.address) != nil,
                    ]
                }
            }
            func tile() -> Bookmark? {
                if let at = request["at"] as? Int, marks.tiles.indices.contains(at) {
                    return marks.tiles[at]
                }
                return (request["id"] as? String).flatMap(UUID.init).flatMap { id in marks.tiles.first { $0.id == id } }
            }
            var said: [String: Any] = [:]
            switch request["action"] as? String ?? "list" {
            case "add":
                if let tab = find(request, in: browser), request["page"] as? Bool == true {
                    said["problem"] = browser.addTile(from: tab).map { "\($0)" } ?? ""
                } else {
                    said["problem"] = browser.addTile(
                        name: request["name"] as? String ?? "",
                        typed: request["url"] as? String ?? ""
                    ).map { "\($0)" } ?? ""
                }
            case "edit":
                guard let it = tile() else {
                    answer(["error": "no such tile"])
                    return
                }
                said["problem"] = browser.editTile(
                    it.id,
                    name: request["name"] as? String ?? it.title,
                    typed: request["url"] as? String ?? it.url ?? ""
                )
                .map { "\($0)" } ?? ""
            case "move":
                guard let it = tile(),
                      let to = request["to"] as? Int
                else {
                    answer(["error": "move needs a tile and to"])
                    return
                }
                if browser.tilesEditable {
                    marks.moveTile(it.id, to: to)
                } else {
                    said["problem"] = "notEditable"
                }
            case "remove":
                guard let it = tile() else {
                    answer(["error": "no such tile"])
                    return
                }
                if browser.tilesEditable {
                    marks.removeTile(it.id)
                } else {
                    said["problem"] = "notEditable"
                }
            case "open":
                guard let it = tile(), let url = it.address else {
                    answer(["error": "no such tile"])
                    return
                }
                browser.openBookmark(url)
            case "on", "off":
                browser.prefs.homeTiles = request["action"] as? String == "on"
            case "newtab":
                browser.newTab()
            case "private":
                browser.newShyTab()
            case "list", "drawn":
                break
            default:
                answer(["error": "tiles: list, add, edit, move, remove, open, on, off, newtab, private"])
                return
            }
            said["tiles"] = list()
            said["showing"] = HomeTiles.showing(browser)
            said["editable"] = browser.tilesEditable
            said["count"] = HomeTiles.count(browser)
            said["height"] = Double(HomeGrid.height(browser))
            said["fetches"] = Favicons.shared.fetchesForTiles
            said["offered"] = browser.active.map(browser.offersTile) ?? false
            said["blank"] = browser.active?.isBlank ?? false
            said["shy"] = browser.active?.shy ?? false
            said["folder"] = marks.homeFolder?.title ?? ""
            answer(said)

        case "openmark":
            // A bookmark opened as the bar opens one. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "openmark only works on a --test run"])
                return
            }
            guard let text = request["url"] as? String,
                  let url = URL(string: text)
            else {
                answer(["error": "openmark needs a url"])
                return
            }
            browser.openBookmark(url)
            answer(["active": browser.active?.id.uuidString ?? ""])

        case "pin":
            // Pin a tab, or unpin it with "off". Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "pin only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            // "listed": pinned as a row, or an existing pin made a row
            // (true) or a square (false).
            // "at": let go there, as the column's drag lets go (PinDrop):
            // among the squares (or the rows, with "listed"), or with "off"
            // among the tabs in no group — or into "group".
            var taken: Bool?
            if let at = request["at"] as? Int {
                if request["off"] as? Bool == true {
                    taken = browser.unpinDropped(tab, at: at, group: (request["group"] as? String).flatMap(UUID.init))
                } else {
                    taken = browser.pinDropped(tab, listed: request["listed"] as? Bool ?? false, at: at)
                }
            } else if request["off"] as? Bool == true {
                browser.unpin(tab)
            } else if request["home"] as? Bool == true {
                browser.goHome(tab)
            }
            // "icon": a click on a pinned row's icon (PinIconHome), as the
            // icon's own tap does; "took" says whether it was armed.
            else if request["icon"] as? Bool == true {
                taken = PinIconHome.clicked(tab, in: browser)
            }
            // "rehome": Replace Pinned Page with Current URL, as the pin's
            // menu does.
            else if request["rehome"] as? Bool == true {
                browser.rehome(tab)
            }
            // "everywhere": Keep in Every Space (true) or Only in This Space
            // (false), as the pin's menu does.
            else if let everywhere = request["everywhere"] as? Bool, tab.pin != nil {
                if everywhere {
                    browser.shareEverywhere(tab)
                } else {
                    browser.keepHere(tab)
                }
            } else if let listed = request["listed"] as? Bool, tab.pin != nil {
                browser.setListed(tab, listed)
            } else {
                browser.pin(tab, listed: request["listed"] as? Bool ?? false)
            }
            answer([
                "pin": tab.pin ?? "",
                "listed": tab.listed,
                "everywhere": tab.everywhere,
                "pinned": browser.pinnedCount,
                "home": tab.home?.absoluteString ?? "",
                "address": tab.address?.absoluteString ?? "",
                "editingLetter": browser.editingPin == tab.id,
                "taken": taken.map { $0 as Any } ?? NSNull(),
                // A pinned row's icon while it takes the pin home
                // (PinIconHome): its centre, from the window's top left.
                "icon": PinIconHome.centre(of: tab.id).map { $0 as Any } ?? NSNull(),
            ])

        case "dnsfail":
            // Test run: the next TIMES loads of HOST fail as if its name
            // couldn't be looked up (DNSRetry); "network": true, as if the
            // Mac's network had just changed. What is left to fail.
            guard Store.testing else {
                answer(["error": "dnsfail only works on a --test run"])
                return
            }
            if let host = (request["host"] as? String)?.lowercased() {
                DNSRetry.testFailures[host] = request["times"] as? Int ?? 1
            }
            if request["network"] as? Bool == true {
                DNSRetry.networkChanged()
            }
            answer(["left": DNSRetry.testFailures])

        case "select":
            // Picking a tab takes the window over, which the bench never does
            // to someone using it: only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "select only works on a --test run — it would take your window over"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            browser.select(tab, taking: true)
            answer(describe(tab))

        case "text":
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            house(tab)
            tab.web.evaluateJavaScript("document.body ? document.body.innerText : ''") { value, error in
                MainActor.assumeIsolated {
                    if let error {
                        answer(["error": error.localizedDescription])
                        return
                    }
                    var text = (value as? String) ?? ""
                    var cut = false
                    if text.count > 120_000 {
                        text = String(text.prefix(120_000))
                        cut = true
                    }
                    answer([
                        "text": text,
                        "truncated": cut,
                        "url": tab.address?.absoluteString ?? "",
                        "title": tab.title,
                    ])
                }
            }

        case "nowplaying":
            // Whether this app is the Mac's Now Playing app, the one the media
            // keys and AirPods taps go to, as WebKit has it for the tab's
            // page (#512). WebKit's own tests ask the same way; a test run
            // only, since it is WebKit's private side.
            guard Store.testing else {
                answer(["error": "nowplaying only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let ask = NSSelectorFromString("_requestActiveNowPlayingSessionInfo:")
            guard tab.web.responds(to: ask), let imp = tab.web.method(for: ask) else {
                answer(["error": "this WebKit has no Now Playing info"])
                return
            }
            typealias Reply = @convention(block) (ObjCBool, ObjCBool, NSString?, Double, Double, Int) -> Void
            typealias Ask = @convention(c) (AnyObject, Selector, Reply) -> Void
            let reply: Reply = { active, registered, title, _, _, _ in
                MainActor.assumeIsolated {
                    answer([
                        "active": active.boolValue,
                        "registered": registered.boolValue,
                        "title": (title as String?) ?? "",
                        "hushing": tab.hushing,
                        "pacing": tab.pacing,
                    ])
                }
            }
            unsafeBitCast(imp, to: Ask.self)(tab.web, ask, reply)

        case "imageData":
            // What Copy Image fetches, timed, without touching the pasteboard:
            // a test run must never take the person's clipboard.
            guard let tab = find(request, in: browser),
                  let url = (request["url"] as? String).flatMap(URL.init(string:))
            else {
                answer(["error": "imageData needs id and url"])
                return
            }
            let started = CACurrentMediaTime()
            Task { @MainActor in
                let data = await browser.imageData(at: url, in: tab)
                answer([
                    "bytes": data?.count ?? -1,
                    "ms": Int((CACurrentMediaTime() - started) * 1000),
                    "reasonable": data.map(Browser.reasonable) ?? false,
                ])
            }

        case "page":
            // bench-mcp's page scripts (PageScripts, shared with coding
            // agents), run in Search's own world: read the page or outline
            // it, touch one element of the last read, or check a condition.
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            house(tab)
            func int(_ key: String, _ otherwise: Int) -> Int {
                (request[key] as? NSNumber)?.intValue ?? otherwise
            }
            let key = "__benchMCP"
            let script: String
            switch request["script"] as? String {
            case "read":
                script = PageScripts.read(
                    key: key,
                    snap: int("snap", 1),
                    most: int("most", 300),
                    longest: int("longest", 20000),
                    text: request["text"] as? Bool ?? true
                )
            case "touch":
                script = PageScripts.touch(
                    key: key,
                    snap: int("snap", 0),
                    index: int("index", -1),
                    how: request["how"] as? String ?? "",
                    text: request["text"] as? String,
                    replace: request["replace"] as? Bool ?? true
                )
            case "check":
                script = PageScripts.check(request["condition"] as? [String: Any] ?? [:])
            case "outline":
                script = PageScripts.outline(
                    key: key,
                    snap: int("snap", 1),
                    options: request["options"] as? [String: Any] ?? [:]
                )
            default:
                answer(["error": "page needs a script: read, touch, check or outline"])
                return
            }
            tab.web.evaluateJavaScript(script, in: nil, in: Web.world) { result in
                switch result {
                case .success(let value):
                    answer(["value": Bench.plain(value)])
                case .failure(let error):
                    answer(["error": error.localizedDescription])
                }
            }

        case "agents":
            // Coding agents (AgentControl): what is connected and asked, and
            // the prompt answered as its buttons would. Only on a SEARCH_PROBE
            // run: on yours, only your click answers it.
            guard Store.testing else {
                answer(["error": "agents only works on a --test run"])
                return
            }
            let agents = AgentControl.shared
            switch request["action"] as? String ?? "state" {
            case "allow":
                agents.answerForTest(
                    allow: true,
                    seesTabs: request["tabs"] as? Bool ?? false,
                    always: request["always"] as? Bool ?? false,
                    simulate: request["simulate"] as? Bool ?? false
                )
            // Remembered agents (AgentTrust), in this world's own keychain
            // item: listed; one remembered by a requirement given here, for
            // a launcher a harness can't have signed; forgotten.
            case "trusted":
                break
            case "trust":
                // "agedDays": granted that many days ago, to see it run out.
                let added = Date().addingTimeInterval(-86_400 * (request["agedDays"] as? Double ?? 0))
                let ok = AgentTrust.shared.rememberSimulated(
                    client: request["client"] as? String ?? "",
                    requirement: request["requirement"] as? String ?? "",
                    added: added
                )
                guard ok else {
                    answer(["error": "nothing remembered: this build has nowhere safe to keep it"])
                    return
                }
            case "forget":
                if let client = request["client"] as? String {
                    for entry in AgentTrust.shared.remembered
                        where entry.client == client {
                        AgentTrust.shared.forget(entry.id)
                    }
                } else {
                    AgentTrust.shared.forgetAll()
                }
            // Idle and letting go sooner, in seconds.
            case "idle":
                agents.idleForTest = request["after"] as? Double
                agents.letGoForTest = request["letGo"] as? Double
            // "all": Don't Allow All.
            case "deny":
                agents.answerForTest(allow: false, seesTabs: false, all: request["all"] as? Bool ?? false)
            // The question's Allow pressed with no click behind it, as
            // Accessibility would press it: ignored.
            case "press":
                if let session = agents.asking {
                    agents.answer(session, allow: true, event: nil)
                }
            // A click made on one of the question's controls ("allow",
            // "deny", "tabs"), or beside it, now or stamped from before the
            // question was up: only a fresh one on the control counts.
            // A hidden probe's window is laid out on demand: the question
            // drawn, so its controls are there to be clicked.
            case "draw":
                browser.window?.contentView?.layoutSubtreeIfNeeded()
            case "click":
                let which = request["on"] as? String ?? "allow"
                let made = agents.madeClick(
                    on: which,
                    inside: request["outside"] as? Bool != true,
                    stale: request["stale"] as? Bool == true
                )
                guard let made, let session = agents.asking else {
                    answer(["error": "the question isn't drawn"])
                    return
                }
                switch which {
                case "tabs":
                    agents.toggleTabs(event: made)
                case "always":
                    agents.toggleAlways(event: made)
                default:
                    agents.answer(session, allow: which == "allow", all: which == "denyAll", event: made)
                }
            // Every agent's Stop, as File › Stop Agent; with "client", that
            // one's alone, as its card's.
            case "stop":
                if let client = request["client"] as? String {
                    guard let one = agents.sessions.first(where: { $0.client == client }) else {
                        answer(["error": "no agent \(client)"])
                        return
                    }
                    agents.stopSession(one)
                } else {
                    agents.stopSession()
                }
            // The switch in Settings turned off, as its click would.
            case "off":
                browser.prefs.agents = false
            default:
                break
            }
            var out = agents.state
            out["usable"] = AgentTrust.shared.usable
            out["trusted"] = AgentTrust.shared.remembered.map {
                [
                    "client": $0.client,
                    "requirement": $0.requirement,
                    "team": $0.team,
                    "suspended": $0.suspended ?? false,
                    "expires": $0.expires.timeIntervalSince1970,
                    "used": $0.used.timeIntervalSince1970,
                ]
            }
            answer(out)

        case "agent":
            // A tab's whole user agent, as another browser's would read, until
            // it is set back with none. Only on a SEARCH_PROBE run: a page
            // answers to it.
            guard Store.testing else {
                answer(["error": "agent only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            tab.web.customUserAgent = request["ua"] as? String
            answer(["ua": tab.web.customUserAgent ?? ""])

        case "downloads-rows":
            // The Downloads panel's current rows and its Completed list, and
            // with "press": RETRY or RESUME, that row's own button, as the
            // panel calls it (Tests/download_retry.py). Only on a test run.
            guard Store.testing else {
                answer(["error": "downloads-rows only works on a --test run"])
                return
            }
            let entries = browser.fetches.entries
            // The answer the question about a file downloaded before gets
            // (idea 512): "again", "finder", or "cancel".
            if let twice = request["twice"] as? String {
                Browser.twiceAnswerForTest = twice
            }
            if let press = request["press"] as? String {
                let index = request["index"] as? Int ?? 0
                guard entries.indices.contains(index) else {
                    answer(["error": "no row \(index)"])
                    return
                }
                switch press {
                case "retry":
                    browser.retryDownload(entries[index])
                case "resume":
                    browser.resumeDownload(entries[index])
                default:
                    answer(["error": "press retry or resume"])
                    return
                }
            }
            answer([
                "rows": browser.fetches.entries.map { entry in
                    [
                        "name": entry.name,
                        "state": "\(entry.state)",
                        "canResume": entry.canResume,
                        "canRetry": entry.canRetry,
                        "completed": entry.completedBytes,
                        "total": entry.totalBytes,
                        "error": entry.errorDescription ?? "",
                        "file": entry.destination?.path ?? "",
                        "spotlit": entry.spotlit,
                    ] as [String: Any]
                },
                "completed": browser.loot.kept.map { ["name": $0.name, "path": $0.path] },
                "started": browser.gauge.started,
                "asked": Dialogs.askedInTest,
                "revealed": Browser.revealedForTest,
                "showing": browser.hoarding || browser
                    .downloadsHanging || (browser.sidePanelShown && browser.sidePanel == .downloads),
            ])

        case "devmode":
            // Developer Mode (DevMode.swift) for a tab's site, as its site
            // card's switch and ⇧⌥⌘I set it: "set" true/false, "cache"
            // true/false for its cache off, "reload" true reloads as ⌘R
            // does. Test runs only.
            guard Store.testing else {
                answer(["error": "devmode only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let mode = DevMode.shared
            if let on = request["set"] as? Bool {
                mode.set(on, for: tab.pageAddress, shy: tab.shy)
            }
            if request["toggle"] as? Bool == true {
                browser.select(tab)
                browser.toggleDeveloperMode()
            }
            if let off = request["cache"] as? Bool {
                mode.setSkipsCache(off, for: tab.pageAddress)
            }
            if let on = request["reach"] as? Bool {
                mode.setReachesLocal(on, for: tab)
            }
            if request["reload"] as? Bool == true {
                tab.reload()
            }
            answer([
                "on": mode.isOn(tab),
                "local": mode.local,
                "reach": mode.reachesLocal(tab.pageAddress, shy: tab.shy),
                "cacheOff": mode.skipsCache(tab.pageAddress),
                "sites": mode.sites,
                "address": tab.pageAddress?.absoluteString ?? "",
                "command": Command.named("view.developerMode") != nil,
            ])

        case "screenshots":
            // Screenshots in Downloads (Screenshots.swift): what is watched,
            // whether it was refused. Test runs only, on a folder of the
            // test's (downloads.screenshots.folder), never the Mac's.
            guard Store.testing else {
                answer(["error": "screenshots only works on a --test run"])
                return
            }
            if let on = request["set"] as? Bool {
                browser.prefs.screenshotsInDownloads = on
            }
            answer([
                "on": browser.prefs.screenshotsInDownloads,
                "folder": Screenshots.shared.folder?.path ?? "",
                "refused": Screenshots.shared.refused?.path ?? "",
                "completed": browser.loot.kept.map { ["name": $0.name, "from": $0.from, "path": $0.path] },
            ])

        case "pinpreview":
            // A pin's glance (PinPreview.swift) as it stands: why a card
            // would not show now, what it says is waiting, and with "picture"
            // the picture it would show — fetched as the card fetches it,
            // and the pin's sleep after. Test runs only.
            guard Store.testing else {
                answer(["error": "pinpreview only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            if request["hover"] as? Bool == true {
                PinPreview.hover(true, tab: tab, in: browser)
            }
            var out: [String: Any] = [
                "refusal": PinPreview.refusal(tab, in: browser) ?? "",
                "unread": PinPreview.glance(tab) ?? "",
                "title": tab.title,
                "asleep": tab.asleep,
                "built": tab.built != nil,
                "shown": PinPreview.isShown,
                "on": browser.prefs.pinPreviews,
                "last": PinPreview.last,
            ]
            guard request["picture"] as? Bool == true else {
                answer(out)
                return
            }
            tab.preview(width: PinPreviewCard.width) { image in
                out["picture"] = image.map { NSStringFromSize($0.size) } ?? ""
                out["asleepAfter"] = tab.asleep
                out["builtAfter"] = tab.built != nil
                answer(out)
            }

        case "kept":
            // A sleeping tab's picture, as kept for its waking, written to a
            // file: its size in pixels, what NSImage makes of it, and the
            // page's own size. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "kept only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            var out: [String: Any] = [
                "asleep": tab.asleep,
                "page": tab.built.map { NSStringFromSize($0.bounds.size) } ?? "none",
            ]
            if let data = tab.keptPicture {
                if let path = request["path"] as? String {
                    try? data.write(to: URL(fileURLWithPath: path))
                }
                if let rep = NSBitmapImageRep(data: data) {
                    out["pixels"] = "\(rep.pixelsWide)x\(rep.pixelsHigh)"
                }
                if let image = NSImage(data: data) {
                    out["image"] = NSStringFromSize(image.size)
                }
            }
            if let cover = tab.cover {
                out["cover"] = NSStringFromSize(cover.size)
            }
            answer(out)

        case "player":
            // What plays in another tab, at the foot of the sidebar
            // (Player.swift): the tab it is for, and whether it was paused
            // from there. With "act", what its buttons do first — still,
            // play or away — or "go", a click on it, which takes the window
            // over: a test run only, as select is.
            if let act = request["act"] as? String {
                guard Store.testing else {
                    answer(["error": "player's act only works on a --test run"])
                    return
                }
                guard let tab = browser.player else {
                    answer(["error": "nothing plays out of sight"])
                    return
                }
                switch act {
                case "still":
                    tab.still()
                case "play":
                    tab.playAgain()
                case "away":
                    tab.handPause()
                case "go":
                    browser.goToPlayer(tab)
                default:
                    answer(["error": "act is still, play, away or go"])
                    return
                }
            }
            let tab = browser.player
            answer([
                "tab": tab.map { Bench.short($0) } ?? "",
                "tabs": browser.players.map { Bench.short($0) },
                "stilled": tab?.stilled ?? false,
                "noisy": tab?.noisy ?? false,
                "sounding": browser.sounding.count,
            ])

        case "eval":
            // "little": true, in the newest small window's page.
            guard let tab = page(request, in: browser) else {
                answer(missing(request))
                return
            }
            guard let js = request["js"] as? String else {
                answer(["error": "eval needs js"])
                return
            }
            house(tab)
            // Search's own world is where its page scripts live (see Web.world).
            if request["world"] as? String == "search" {
                tab.web.evaluateJavaScript(js, in: nil, in: Web.world) { result in
                    switch result {
                    case .success(let value):
                        answer(["value": Bench.plain(value)])
                    case .failure(let error):
                        answer(["error": error.localizedDescription])
                    }
                }
                return
            }
            tab.web.evaluateJavaScript(js) { value, error in
                MainActor.assumeIsolated {
                    if let error {
                        answer(["error": error.localizedDescription])
                        return
                    }
                    answer(["value": Bench.plain(value)])
                }
            }

        case "tap":
            // A real click on an element, delivered to the view as mouse
            // events — trusted, as a hand's is — where `click` only runs
            // element.click() in the page, which a password manager, for one,
            // is right to ignore. `text=Sign in` picks a button or link by its
            // words. "little": true, in the newest small window's page. Only
            // on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "tap only works on a --test run — it would click in your page"])
                return
            }
            guard let tab = page(request, in: browser),
                  let selector = request["selector"] as? String
            else {
                answer(missing(request))
                return
            }
            house(tab)
            let view = tab.web
            view.evaluateJavaScript(Bench.locate(selector)) { value, error in
                MainActor.assumeIsolated {
                    guard let point = value as? [Double], point.count == 2, view.window != nil else {
                        answer(["error": error?.localizedDescription ?? "nothing matches \(selector)"])
                        return
                    }
                    // Held while clicking: "shift", "cmd", "opt".
                    var held: NSEvent.ModifierFlags = []
                    for name in request["mods"] as? [String] ?? [] {
                        if name == "shift" {
                            held.insert(.shift)
                        }
                        if name == "cmd" {
                            held.insert(.command)
                        }
                        if name == "opt" {
                            held.insert(.option)
                        }
                    }
                    // "button": "middle" clicks with the middle button.
                    let middle = request["button"] as? String == "middle"
                    PageHands.click(view, at: point, held: held, middle: middle)
                    answer(["ok": true, "at": point.map { Int($0) }])
                }
            }

        case "click", "type", "submit":
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            guard let selector = request["selector"] as? String else {
                answer(["error": "\(verb) needs a selector"])
                return
            }
            house(tab)
            let text = request["text"] as? String ?? ""
            tab.web.evaluateJavaScript(Bench.act(verb, selector: selector, text: text)) { value, error in
                MainActor.assumeIsolated {
                    if let error {
                        answer(["error": error.localizedDescription])
                        return
                    }
                    let said = (value as? String) ?? "?"
                    answer(said == "ok" ? ["ok": true] : ["error": said])
                }
            }

        case "towindow":
            // A tab to another window, as its menu's Move to Window does: to
            // the Nth, or a new one. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "towindow only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            if let at = request["at"] as? [Double], at.count == 2 {
                // Let go at a point of the screen, as a drag out of the row.
                let taken = browser.dragOut(tab, at: NSPoint(x: at[0], y: at[1]))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    answer([
                        "taken": taken,
                        "windows": Browsers.all.count,
                    ])
                }
                return
            }
            let n = request["to"] as? Int
            let target = n.flatMap { Browsers.all.indices.contains($0 - 1) ? Browsers.all[$0 - 1] : nil }
            if n != nil, target == nil {
                answer(["error": "no window \(n ?? 0)"])
                return
            }
            browser.moveToWindow(tab, target)
            answer(["windows": Browsers.all.count])

        case "iphoneask":
            // The iPhone beta's waitlist places (IPhoneAsk.swift). "state":
            // what each place would show now. "help": Help › Search for
            // iPhone…, pressed through the menu. "join EMAIL SPOT": the press
            // the line's Join makes (or, with "news", the card's) (OptInForm.send), to SEARCH_OPTIN_URL —
            // a test run's own server, never the site. "dismiss": Not now.
            // "reset": as on a new install. "path" (+ "spot", "opened"): the
            // line or the card drawn off screen to a PNG.
            guard Store.testing else {
                answer(["error": "iphoneask only works on a --test run"])
                return
            }
            let store = Store.settings
            func state() -> [String: Any] {
                let help = NSApp.mainMenu?.items.first { $0.title == "Help" }?.submenu
                if let help {
                    help.delegate?.menuNeedsUpdate?(help)
                }
                return [
                    "open": IPhoneAsk.open(store),
                    "newTab": IPhoneAsk.newTabShows(in: browser),
                    "since": (store.object(forKey: IPhoneAsk.newTabSinceKey) as? Date)?.timeIntervalSince1970 ?? 0,
                    "dismissed": store.bool(forKey: IPhoneAsk.dismissedKey),
                    "joined": OptIn.joined(store),
                    "beta": OptIn.askedBeta(store),
                    "helpMenu": help?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title) ?? [],
                    "card": browser.iphoneAsking,
                ]
            }
            switch request["action"] as? String ?? "state" {
            case "help":
                guard let help = NSApp.mainMenu?.items.first(where: { $0.title == "Help" })?.submenu,
                      let index = help.items.firstIndex(where: { $0.title == IPhoneAsk.menuTitle })
                else {
                    answer(["error": "no \(IPhoneAsk.menuTitle) in Help"])
                    return
                }
                help.performActionForItem(at: index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { answer(state()) }
            case "join":
                guard let email = request["email"] as? String,
                      let spot = IPhoneAsk.Spot(rawValue: request["spot"] as? String ?? "")
                else {
                    answer(["error": "join needs email and spot (about, help, newTab)"])
                    return
                }
                guard ProcessInfo.processInfo.environment["SEARCH_OPTIN_URL"] != nil else {
                    answer(["error": "join needs SEARCH_OPTIN_URL: never the real list from a test"])
                    return
                }
                // "news": the card's press instead, the Mac list ("ticked": with the iPhone box).
                let list: OptIn.List = request["news"] as? Bool == true
                    ? .news(iPhoneBeta: request["ticked"] as? Bool == true) : .iPhoneBeta
                OptIn.send(email: email, list: list, source: spot.source) { outcome in
                    if case .success = outcome {
                        OptIn.remember(list, in: store)
                    }
                    // A turn later, once the menus have been drawn again.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        var now = state()
                        if case .failure(let failure) = outcome {
                            now["failure"] = failure.line
                        } else {
                            now["sent"] = true
                        }
                        answer(now)
                    }
                }
            case "dismiss":
                IPhoneAsk.dismiss(store)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { answer(state()) }
            case "age":
                // The first blank tab's line this many days ago.
                store.set(
                    Date().addingTimeInterval(-86_400 * (request["days"] as? Double ?? 0)),
                    forKey: IPhoneAsk.newTabSinceKey
                )
                answer(state())
            case "reset":
                for key in [
                    IPhoneAsk.dismissedKey,
                    IPhoneAsk.newTabSinceKey,
                    OptIn.joinedKey,
                    OptIn.betaKey,
                    OptIn.shownKey,
                ] {
                    store.removeObject(forKey: key)
                }
                browser.iphoneAsking = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { answer(state()) }
            case "picture":
                guard let path = request["path"] as? String else {
                    answer(["error": "picture needs a path"])
                    return
                }
                let spot = IPhoneAsk.Spot(rawValue: request["spot"] as? String ?? "") ?? .about
                let opened = request["opened"] as? Bool == true
                let root: AnyView
                switch spot {
                case .about:
                    root = AnyView(AboutView(whatsNew: {}))
                case .help:
                    root = AnyView(IPhoneAskCard(close: {}).padding(40).background(Palette.ground))
                case .newTab:
                    root = AnyView(
                        IPhoneAskLine(spot: .newTab, centred: true, opened: opened)
                            .frame(width: Metrics.fieldWidth).padding(30).background(Palette.ground)
                    )
                }
                let host = NSHostingView(rootView: root)
                host.frame = NSRect(origin: .zero, size: host.fittingSize)
                let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = NSApp.effectiveAppearance
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
                    else {
                        answer(["error": "nothing drawn"])
                        return
                    }
                    host.cacheDisplay(in: host.bounds, to: picture)
                    do {
                        try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                        answer(["saved": path, "size": [Int(host.bounds.width), Int(host.bounds.height)]])
                    } catch {
                        answer(["error": error.localizedDescription])
                    }
                    window.contentView = nil
                }
            default:
                answer(state())
            }

        case "news":
            // The card after an update (see WhatsNew.swift), drawn off screen
            // to a PNG — the newest release's, whatever this build's version —
            // or every version's notes; "on" shows the card in the window, and
            // false puts it away.
            guard Store.testing else {
                answer(["error": "news only works on a --test run"])
                return
            }
            guard let release = WhatsNew.releases.first else {
                answer(["error": "no release has a card"])
                return
            }
            if let on = request["on"] as? Bool {
                browser.newsShowing = on
                answer(["showing": on])
                return
            }
            // "again": Search › What's New…, pressed through the menu as a
            // hand would (idea 968); back come the card's state and the item's.
            if request["again"] as? Bool == true {
                guard let app = NSApp.mainMenu?.items.first?.submenu,
                      let index = app.items.firstIndex(where: { $0.title == "What's New…" })
                else {
                    answer(["error": "no What's New… in the Search menu"])
                    return
                }
                browser.newsShowing = false
                app.update()
                let enabled = app.items[index].isEnabled
                app.performActionForItem(at: index)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    answer([
                        "showing": browser.newsShowing,
                        "enabled": enabled,
                        "menu": app.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title),
                    ])
                }
                return
            }
            // "rows": the card's switches, in its order, as it would open now.
            if request["rows"] as? Bool == true {
                let rows = WhatsNew.rows(for: release, prefs: browser.prefs)
                answer([
                    "version": release.version,
                    "first": (rows.leading + rows.own).map(\.title),
                    "earlier": rows.earlier.map(\.title),
                ])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "news needs a path"])
                return
            }
            let root: AnyView = request["about"] as? Bool == true
                ? AnyView(AboutView(whatsNew: {}))
                : request["notes"] as? Bool == true
                ? AnyView(ReleaseNotesPanel {}.padding(40).background(Palette.ground))
                :
                AnyView(
                    WhatsNewCard(release: release, close: {}, settings: {}).padding(40)
                        .background(Palette.ground)
                )
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSApp.effectiveAppearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
                else {
                    answer(["error": "nothing drawn"])
                    return
                }
                host.cacheDisplay(in: host.bounds, to: picture)
                do {
                    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    answer(["saved": path, "size": [Int(host.bounds.width), Int(host.bounds.height)]])
                } catch {
                    answer(["error": error.localizedDescription])
                }
                window.contentView = nil
            }

        case "quit":
            // ⌘Q, on a test run: the app ends the way it does for you, the
            // session and windows.json written on the way out.
            guard Store.testing else {
                answer(["error": "quit only works on a --test run"])
                return
            }
            answer(["quitting": true])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }

        case "alive":
            // What is still in memory: tabs, their page views, and the web
            // processes those views run in, against what the rows hold. A
            // closed tab or window should leave nothing behind here
            // (Tests/memory_close.py). Read a turn later, once whatever the
            // close let go of has been released. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "alive only works on a --test run"])
                return
            }
            DispatchQueue.main.async {
                let pages = Web.pages.allObjects
                let pids = Set(pages.compactMap { $0.value(forKey: "_webProcessIdentifier") as? Int }.filter { $0 > 0 })
                // The shared helpers too, where this WebKit names them.
                let ask: (NSObject?, String) -> Int = { object, name in
                    guard let object, object.responds(to: NSSelectorFromString(name)) else {
                        return 0
                    }
                    return object.value(forKey: name) as? Int ?? 0
                }
                answer([
                    "tabs": Tab.live.allObjects.count,
                    "pages": pages.count,
                    "processes": pids.sorted(),
                    "inRows": Browsers.all.reduce(0) { $0 + $1.tabs.count + $1.parkedTabs.count },
                    "built": Browsers.all.reduce(0) { $0 + ($1.tabs + $1.parkedTabs).filter { $0.built != nil }.count },
                    "windows": Browsers.all.count,
                    "urls": pages.map { $0.url?.absoluteString ?? "" },
                    "gpu": pages.map { ask($0, "_gpuProcessIdentifier") }.first { $0 > 0 } ?? 0,
                    "network": pages.map { ask($0.configuration.websiteDataStore, "_networkProcessIdentifier") }
                        .first { $0 > 0 } ?? 0,
                ])
            }

        case "holdpage":
            // Holds a tab's page view, as a call still waiting on the page
            // does, so a test can close or sleep the tab and see whether the
            // page and its process go anyway (#1806). "release": true lets
            // go of every one held. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "holdpage only works on a --test run"])
                return
            }
            if request["release"] as? Bool == true {
                Bench.heldPages = []
                answer(["held": 0])
                return
            }
            if request["id"] != nil {
                guard let tab = find(request, in: browser),
                      let web = tab.built
                else {
                    answer(["error": "no page to hold"])
                    return
                }
                Bench.heldPages.append(web)
            }
            answer(["held": Bench.heldPages.count, "closed": Bench.heldPages.map { Web.closed($0) }])

        case "windows":
            // The windows, oldest first, and what the tests do to them. Only
            // on a SEARCH_PROBE run: it opens and closes windows.
            guard Store.testing else {
                answer(["error": "windows only works on a --test run"])
                return
            }
            let n = (request["n"] as? Int).map { $0 - 1 }
            switch request["action"] as? String {
            case "new":
                Browsers.newWindow()
            case "close":
                guard let n, Browsers.all.indices.contains(n) else {
                    answer(["error": "no window \((n ?? -1) + 1)"])
                    return
                }
                Browsers.all[n].window?.close()
            case "reopen":
                _ = Browsers.reopenWindow()
            case "front":
                // The Nth window as if it had come to the front; a hidden
                // probe's windows never become key on their own.
                guard let n, Browsers.all.indices.contains(n) else {
                    answer(["error": "no window \((n ?? -1) + 1)"])
                    return
                }
                Browsers.becameKey(Browsers.all[n])
            case "link":
                // A link from another app, the way macOS hands it over, and
                // "sender" the app's name, as its event says.
                guard let text = request["url"] as? String,
                      let url = URL(string: text)
                else {
                    answer(["error": "link needs a url"])
                    return
                }
                Links.arrived(url, sender: request["sender"] as? String)
            case "link-in":
                // One opened in the space chosen for it, as the chooser opens it.
                guard let text = request["url"] as? String,
                      let url = URL(string: text),
                      let space = (request["space"] as? String).flatMap(UUID.init(uuidString:))
                else {
                    answer(["error": "link-in needs a url and a space"])
                    return
                }
                answer(["opened": Links.open(url, in: space, little: request["little"] as? Bool == true)])
                return
            case "frame":
                guard let n,
                      Browsers.all.indices.contains(n),
                      let f = request["frame"] as? [Double],
                      f.count == 4
                else {
                    answer(["error": "frame needs N X Y W H"])
                    return
                }
                Browsers.all[n].window?.setFrame(NSRect(x: f[0], y: f[1], width: f[2], height: f[3]), display: false)
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                answer(
                    [
                        "windows": Browsers.all.enumerated().map { index, b -> [String: Any] in
                            [
                                "n": index + 1,
                                "front": b === Browsers.front,
                                "scene": b.inScene,
                                "shown": b.window?.isVisible ?? false,
                                "files": b.usesFiles,
                                "away": Browsers.isAway(b.window),
                                "space": b.space.name,
                                "tabs": b.tabs.map { $0.address?.absoluteString ?? "" },
                                "ids": b.tabs.map(Bench.short),
                                "profile": Profiles.shared.profile(b.profileID).name,
                                "spaces": b.spaces.map(\.name),
                                "stores": b.tabs.map { $0.store.identifier?.uuidString ?? "default" },
                                "pins": b.tabs.filter { $0.pin != nil }.map { $0.pin ?? "" },
                                "frame": b.window.map { NSStringFromRect($0.frame) } ?? "",
                                // Profiles in one window (OneWindow.swift): tucked
                                // behind another profile's, and in the Window menu or not.
                                "tucked": b.tucked,
                                "merge": b.mergeID?.uuidString ?? "",
                                "inWindowMenu": !(b.window?.isExcludedFromWindowsMenu ?? true),
                                "folded": b.folded,
                                "open": b.isOpen,
                                "shut": b.shut,
                            ]
                        },
                        "closedWindows": Browsers.lastClosedAt != nil,
                        "keptAway": Browsers.keptAway,
                        "littles": LittleWindow.all.map { $0.tab.address?.absoluteString ?? "" },
                    ]
                )
            }

        case "middle":
            // The middle button pressed and let go at X Y of a tab's page (its
            // own points from the top left), handed to its view as AppKit
            // would: the page sees trusted mousedown, mouseup and auxclick.
            // Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "middle only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser), let x = request["x"] as? Double, let y = request["y"] as? Double
            else {
                answer(missing(request))
                return
            }
            house(tab)
            let web = tab.web
            let before = browser.tabs.count
            let inView = NSPoint(x: x, y: web.isFlipped ? y : web.bounds.height - y)
            let point = web.convert(inView, to: nil)
            for type in [NSEvent.EventType.otherMouseDown, .otherMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: type,
                    location: point,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: web.window?.windowNumber ?? 0,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 1,
                    pressure: type == .otherMouseDown ? 1 : 0
                ) else {
                    continue
                }
                // A made event is button 0; the middle is 2, set on its CG form.
                guard let cg = event.cgEvent else {
                    continue
                }
                cg.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                let middle = NSEvent(cgEvent: cg) ?? event
                if type == .otherMouseDown {
                    web.otherMouseDown(with: middle)
                } else {
                    web.otherMouseUp(with: middle)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                answer(["tabsBefore": before, "tabsAfter": browser.tabs.count])
            }

        case "columnmenu":
            // A right-click at X Y of the window (from its top left) as the
            // column takes it: what the click lands on, and the menu that
            // comes up there — the column's own (ColumnMenu), a row's, or
            // none. "paste": text put on a pasteboard of the bench's own,
            // which Paste and Go reads instead of the Mac's clipboard.
            // "pick": that item chosen. Only on a SEARCH_PROBE run; nothing
            // is drawn and no menu is shown.
            guard Store.testing else {
                answer(["error": "columnmenu only works on a --test run"])
                return
            }
            guard let window = browser.window,
                  let frame = window.contentView?.superview,
                  let x = request["x"] as? Double,
                  let y = request["y"] as? Double
            else {
                answer(["error": "columnmenu needs an x and a y"])
                return
            }
            let board = NSPasteboard(name: NSPasteboard.Name("search.bench.column"))
            board.clearContents()
            if let text = request["paste"] as? String {
                board.setString(text, forType: .string)
            }
            ColumnMenu.board = board
            let point = NSPoint(x: x, y: Double(window.frame.height) - y)
            DragStrip.probingRightClick = true
            let hit = frame.hitTest(frame.convert(point, from: nil))
            DragStrip.probingRightClick = false
            let event = NSEvent.mouseEvent(
                with: .rightMouseDown,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )
            let menu = event.flatMap { hit?.menu(for: $0) }
            let titles = menu?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title) ?? []
            let before = browser.tabs.count
            if let pick = request["pick"] as? String,
               let menu,
               let index = menu.items.firstIndex(where: { $0.title == pick }) {
                menu.performActionForItem(at: index)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (request["pick"] == nil ? 0 : 0.6)) {
                ColumnMenu.board = .general
                answer([
                    "hit": hit.map { String(describing: type(of: $0)) } ?? "",
                    "items": titles,
                    "tabsBefore": before,
                    "tabsAfter": browser.tabs.count,
                    "urls": browser.tabs.map { $0.address?.absoluteString ?? "" },
                    "tuning": browser.tuning,
                    "settingsPage": browser.settingsPage.rawValue,
                    "folders": browser.pinFolders.map(\.name),
                    "launching": browser.launching,
                    "activeBlank": browser.active?.isBlank ?? false,
                ])
            }

        case "picturemenu":
            // The right-click menu over a picture, as PageView makes it from
            // WebKit's (PictureMenu.shape), from a menu of WebKit's that is
            // only described — "items": its items' identifiers, in order —
            // never shown. "src": the picture's address, "keep": an
            // extension's right-click items are about. The titles it ends
            // with, and whether it became this app's. Test runs only.
            guard Store.testing else {
                answer(["error": "picturemenu only works on a --test run"])
                return
            }
            guard let tab = page(request, in: browser),
                  let ids = request["items"] as? [String]
            else {
                answer(missing(request))
                return
            }
            house(tab)
            let menu = NSMenu()
            for id in ids {
                let item = NSMenuItem(
                    title: id.replacingOccurrences(of: "WKMenuItemIdentifier", with: ""),
                    action: nil,
                    keyEquivalent: ""
                )
                item.identifier = NSUserInterfaceItemIdentifier(id)
                menu.addItem(item)
            }
            let url = (request["src"] as? String).flatMap(URL.init(string:))
            let web = tab.web
            let replaced = PictureMenu.shape(
                menu,
                picture: url,
                keep: request["keep"] as? Bool == true,
                items: { web.pictureItems?($0) ?? [] },
                retarget: { $0.representedObject = url }
            )
            answer([
                "replaced": replaced,
                "titles": menu.items.filter { !$0.isSeparatorItem }.map(\.title),
                "retargeted": menu.items.filter { $0.representedObject != nil }.map(\.title),
            ])

        case "linkmenu":
            // A right-click at X Y of a tab's page (its own points from the
            // top left), and the item named "pick" chosen from the menu that
            // comes up; "little": true, in the newest small window's page.
            // Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "linkmenu only works on a --test run"])
                return
            }
            guard let tab = page(request, in: browser),
                  let x = request["x"] as? Double,
                  let y = request["y"] as? Double,
                  let pick = request["pick"] as? String
            else {
                answer(missing(request))
                return
            }
            house(tab)
            let web = tab.web
            let inView = NSPoint(x: x, y: web.isFlipped ? y : web.bounds.height - y)
            let point = web.convert(inView, to: nil)
            PageView.picking = pick
            for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: type,
                    location: point,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: web.window?.windowNumber ?? 0,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 1,
                    pressure: type == .rightMouseDown ? 1 : 0
                ) else {
                    continue
                }
                if type == .rightMouseDown {
                    web.rightMouseDown(with: event)
                } else {
                    web.rightMouseUp(with: event)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                PageView.picking = nil
                answer([
                    "tabs": browser.tabs.map { Bench.short($0) },
                    "urls": browser.tabs.map { $0.address?.absoluteString ?? "" },
                    "active": browser.activeID.flatMap { id in browser.tabs.first { $0.id == id } }
                        .map { Bench.short($0) } ?? "",
                    "menu": PageView.lastMenu,
                ])
            }

        case "shot":
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            house(tab)
            let path = (request["path"] as? String)
                ?? NSTemporaryDirectory() + "search-bench-\(Bench.short(tab)).png"
            let width = request["width"] as? Double
            shoot(tab, to: URL(fileURLWithPath: path), width: width, answer)

        case "snap":
            // Capture… (Snap.swift). start, stop and state work the layer as
            // the menu does; area X Y W H, element X Y and page choose as a
            // drag, a click or Whole Page would, the picture going to `path`
            // and to a pasteboard of the bench's own, never the Mac's.
            guard Store.testing else {
                answer(["error": "snap only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let mode = request["mode"] as? String ?? "state"
            func number(_ key: String) -> Double {
                (request[key] as? NSNumber)?.doubleValue ?? 0
            }
            switch mode {
            case "start", "stop", "state":
                if mode == "start" {
                    SnapGeometry.taken = nil
                    NSPasteboard(name: NSPasteboard.Name("search.bench.snap")).clearContents()
                }
                if mode == "start", !browser.snapping {
                    browser.toggleSnap()
                }
                if mode == "stop" {
                    browser.stopSnapping()
                }
                // "taken": what the layer itself last took, from a press
                // handed to the page (split mouse … to view), and the PNG
                // on the bench's own pasteboard, never the Mac's.
                let board = NSPasteboard(name: NSPasteboard.Name("search.bench.snap"))
                let copied = board.data(forType: .png).flatMap(NSBitmapImageRep.init(data:))
                tab.web.evaluateInSearch("!!(window.__officeCapture && window.__officeCapture.live())") { live in
                    answer([
                        "snapping": browser.snapping,
                        "live": (live as? Bool) ?? false,
                        "on": browser.prefs.capturesPages,
                        "taken": SnapGeometry.taken ?? [:],
                        "copied": copied.map { [$0.pixelsWide, $0.pixelsHigh] } ?? [],
                    ])
                }
            case "area", "element", "page":
                house(tab)
                let path = (request["path"] as? String)
                    ?? NSTemporaryDirectory() + "search-bench-snap-\(Bench.short(tab)).png"
                let choose = mode == "area" ? "window.__officeCapture.area(x, y, w, h);"
                    : mode == "element" ? "window.__officeCapture.element(x, y);" : "window.__officeCapture.page();"
                tab.web.callInSearch(
                    SnapGeometry
                        .script +
                        "\nreturn await new Promise(function (answer) { window.__officeCapture.on(answer); \(choose) });",
                    arguments: ["x": number("x"), "y": number("y"), "w": number("w"), "h": number("h")]
                ) { value in
                    guard let choice = SnapGeometry.Choice(value) else {
                        answer(["error": "nothing chosen"])
                        return
                    }
                    browser.snap(
                        choice,
                        in: tab,
                        to: URL(fileURLWithPath: path),
                        board: NSPasteboard(name: NSPasteboard.Name("search.bench.snap")),
                        finished: answer
                    )
                }
            default:
                answer(["error": "snap start|stop|state|area|element|page"])
            }

        case "probe":
            // The state of the window itself, for the bug that is not in a
            // page: which panels are up, whether something modal has the
            // app, and every window the app owns.
            var out: [String: Any] = [
                "settings": browser.tuning,
                "welcome": browser.welcoming,
                "passwords": browser.managing,
                // A question hanging from the window (Ask), still unanswered.
                "sheet": browser.window?.attachedSheet != nil,
                // The button of that question that Return presses.
                "sheetReturn": browser.window?.attachedSheet?.defaultButtonCell?.title ?? "",
                "history": browser.recalling,
                "downloads": browser.hoarding,
                // History › Archived Tabs…: up or not, and what it holds
                // for this window's profile, newest first.
                "archive": browser.archiving,
                "archived": browser.archive.tabs.map { ["url": $0.url.absoluteString, "title": $0.title] },
                "bookmarks": browser.bookmarking,
                // The dropdown off the button, the ⇧⌘B card in it, and how
                // many are kept, for every window alike.
                "bookmarksOpen": browser.bookmarksOpen,
                "bookmarkCard": browser.bookmarkCard != nil,
                "bookmarkCount": browser.bookmarks.count,
                "import": browser.bringingIn != nil,
                "field": browser.editing,
                "suggesting": browser.suggesting != nil,
                "offering": browser.offering != nil,
                "modal": NSApp.modalWindow.map { "\(type(of: $0)) “\($0.title)”" } ?? "",
                "look": browser.prefs.look.rawValue,
                "sidebar": browser.prefs.sidebar,
                "sidePosition": browser.prefs.sidePosition.rawValue,
                "sideWidth": Double(browser.prefs.sideWidth),
                // The column as drawn, and whether it is icons only.
                "columnWidth": Double(browser.prefs.columnWidth),
                "sideIcons": browser.prefs.sideIcons,
                "appearance": NSApp.appearance?.name.rawValue ?? "system",
                "key": NSApp.keyWindow.map { "\(type(of: $0)) “\($0.title)”" } ?? "",
                // What the keyboard goes to in the key window, or the browser's: a find field,
                // a page, or a button it shouldn't be.
                "responder": (NSApp.keyWindow ?? Links.window)?.firstResponder.map { "\(type(of: $0))" } ?? "",
            ]
            // What decides whether the page in front counts as seen and as
            // focused (idea 949): its window, whether that window is visible,
            // key and uncovered, whether the page or a view around it is
            // hidden, whether it has the keys, and every other web view
            // the app holds showing the same address, in which window.
            if let tab = browser.active, let web = tab.built {
                func pages(_ view: NSView) -> [WKWebView] {
                    ((view as? WKWebView).map { [$0] } ?? []) + view.subviews
                        .flatMap(pages)
                }
                let address = web.url?.absoluteString
                let copies = NSApp.windows.flatMap { window in
                    (window.contentView.map(pages) ?? [])
                        .filter { $0 !== web && address != nil && $0.url?.absoluteString == address }
                        .map {
                            [
                                "window": "\(type(of: window))",
                                "hidden": $0.isHiddenOrHasHiddenAncestor,
                                "sameWindow": window === web.window,
                            ]
                        }
                }
                out["pageActivity"] = [
                    "inBrowserWindow": web.window != nil && web.window === browser.window,
                    "window": web.window.map { "\(type(of: $0))" } ?? "",
                    "windowVisible": web.window?.isVisible ?? false,
                    "windowKey": web.window?.isKeyWindow ?? false,
                    "windowUncovered": web.window?.occlusionState.contains(.visible) ?? false,
                    "appActive": NSApp.isActive,
                    "appHidden": NSApp.isHidden,
                    "pageHidden": web.isHiddenOrHasHiddenAncestor,
                    "alpha": Double(web.alphaValue),
                    "hasKeys": (web.window?.firstResponder as? NSView)
                        .map { $0 === web || $0.isDescendant(of: web) } ?? false,
                    "windowResponder": web.window?.firstResponder.map { "\(type(of: $0))" } ?? "",
                    "copies": copies,
                ] as [String: Any]
            }
            // Whether that is the address field's own editor: a find field or
            // a tab's title being renamed is an NSTextView too.
            if let window = browser.window ?? Links.window, let editor = window.firstResponder as? NSTextView {
                out["responderIsAddress"] = Bench.addressField(in: window.contentView)?.currentEditor() === editor
            } else {
                out["responderIsAddress"] = false
            }
            // What the address field shows, typed and offered ending alike;
            // over a private tab, only in a test run, as in `tabs`.
            let hidden = { (tab: Tab?) in !Store.testing && tab?.shy == true }
            out["fieldText"] = hidden(browser.active) ? ""
                : Bench.addressField(in: (browser.window ?? Links.window)?.contentView)?.stringValue ?? ""
            // What the empty field asks for, and its name for VoiceOver.
            let shown = Bench.addressField(in: (browser.window ?? Links.window)?.contentView)
            out["placeholder"] = shown?.placeholderAttributedString?.string ?? shown?.placeholderString ?? ""
            out["fieldName"] = shown?.accessibilityLabel() ?? ""
            // Where the field sits in the window, from its top-left, in
            // points, for what is over what (see `hit`).
            if let shown, let window = browser.window ?? Links.window {
                let r = shown.convert(shown.bounds, to: nil)
                out["fieldFrame"] = [Int(r.minX), Int(window.frame.height - r.maxY), Int(r.width), Int(r.height)]
            }
            out["windows"] = NSApp.windows.map { window -> [String: Any] in
                [
                    "kind": "\(type(of: window))",
                    "title": window.title,
                    "visible": window.isVisible,
                    "level": window.level.rawValue,
                    "frame": [
                        Int(window.frame.minX),
                        Int(window.frame.minY),
                        Int(window.frame.width),
                        Int(window.frame.height),
                    ],
                    "number": window.windowNumber,
                ]
            }
            if let window = browser.window ?? Links.window {
                out["lights"] = Bench.lights(of: window)
                out["ownLights"] = Bench.ownLights(of: window)
            }
            if let tab = browser.active,
               let web = tab.built,
               let window = browser.window ?? Links.window,
               web.window === window {
                let frame = web.convert(web.bounds, to: nil)
                out["activePageFrame"] = [
                    Int(frame.minX),
                    Int(window.frame.height - frame.maxY),
                    Int(frame.width),
                    Int(frame.height),
                ]
            }
            out["keysQuieted"] = PageView.quieted
            // Settings › General › Web Inspector, as each page's WebKit has it.
            let asked = NSSelectorFromString("_developerExtrasEnabled")
            out["inspector"] = browser.tabs.compactMap { tab -> Bool? in
                guard let preferences = tab.built?.configuration.preferences,
                      preferences.responds(to: asked) else {
                    return nil
                }
                return preferences.value(forKey: "developerExtrasEnabled") as? Bool
            }
            // Settings › General › Pages at 120 Hz, as each page's WebKit has
            // it: true is held near 60, WebKit's own default.
            out["prefersNear60FPS"] = browser.tabs.compactMap { tab -> Bool? in
                guard let preferences = tab.built?.configuration.preferences else {
                    return nil
                }
                return FrameRate.prefersNear60(preferences)
            }
            // The column folded away, out for a look, and the lights with it (see Fold.swift).
            out["peek"] = hidden(browser.peekTab) ? "" : browser.peekTab?.address?.absoluteString ?? ""
            out["peekFrom"] = browser.peekFrom?.uuidString ?? ""
            // The peeks waiting on tabs that aren't in front, by the tab
            // each belongs to (see Peek.swift).
            out["parkedPeeks"] = browser.parkedPeeks.map { from, pages in
                [
                    "from": from.uuidString,
                    "url": pages.last?.address?.absoluteString ?? "",
                    "urls": pages.map { $0.address?.absoluteString ?? "" },
                ]
            }
            // The whole front stack, bottom first, and the tabs of the pages
            // showing with it (see Peek.swift).
            out["peeks"] = browser.allPeekPages.map { $0.address?.absoluteString ?? "" }
            out["peekMission"] = browser.peekMission
            out["peeksShown"] = browser.peekInFront
                ? (browser.peekBelow + [browser.peekTab].compactMap { $0 }).map { Bench.short($0) }
                : []
            // Over the page now, or hidden while its tab is not (see peekInFront).
            out["peekShown"] = browser.peekInFront
            // The size the peek's page is drawn at (see Tab.applyRememberedZoom).
            out["peekZoom"] = Double(browser.peekTab?.built?.pageZoom ?? 0)
            out["fetching"] = [
                "showing": browser.gauge.showing,
                "fraction": browser.gauge.fraction ?? -1,
                "done": browser.gauge.done,
            ]
            // Where the peek's page sits in the window, from its top-left corner, in points.
            if let web = browser.peekTab?.built, let window = web.window {
                let r = web.convert(web.bounds, to: nil)
                out["peekFrame"] = [Int(r.minX), Int(window.frame.height - r.maxY), Int(r.width), Int(r.height)]
            }
            // How far WebKit's drawing in the peek's page, and in the page in
            // front, is from the screen's pixels at its worst corner, in pixels
            // (see PageView.setFrameSize); the view's own layer draws none of it.
            func offGrid(_ web: WKWebView?) -> Double? {
                guard let top = web?.layer,
                      let window = web?.window,
                      let root = window.contentView?.superview?.layer else {
                    return nil
                }
                let scale = window.backingScaleFactor
                var most: CGFloat = 0
                func walk(_ layer: CALayer, depth: Int) {
                    let r = layer.convert(layer.bounds, to: root)
                    for v in [r.minX, r.minY, r.maxX, r.maxY] {
                        most = max(most, abs(v * scale - (v * scale).rounded()))
                    }
                    if depth < 9 {
                        layer.sublayers?.forEach { walk($0, depth: depth + 1) }
                    }
                }
                top.sublayers?.forEach { walk($0, depth: 1) }
                return Double(most)
            }
            if let off = offGrid(browser.peekTab?.built) {
                out["peekOffGrid"] = off
            }
            // And where WebKit's own drawing lies in the peek's view: its first
            // layer's edges less the view's, in points. Nothing, filling it.
            if let web = browser.peekTab?.built, let inner = web.layer?.sublayers?.first {
                let f = inner.frame, b = web.bounds
                out["peekInner"] = [f.minX - b.minX, f.minY - b.minY, f.maxX - b.maxX, f.maxY - b.maxY]
                    .map { Double($0) }
            }
            if let off = offGrid(browser.active?.built) {
                out["pageOffGrid"] = off
            }
            out["folded"] = browser.folded
            out["peeking"] = browser.peeking
            out["sideHides"] = browser.prefs.sideHides
            // The page as a card (see Browser.asCards), and what it is made of.
            out["cards"] = [
                "switch": browser.prefs.cards,
                "fullScreen": browser.fullScreen,
                "on": browser.asCards,
                "windowFullScreen": (browser.window ?? Links.window)?.styleMask
                    .contains(.fullScreen) ?? false,
            ]
            out["lightsHidden"] = Fold.titlebar?.isHidden ?? false
            out["siteCard"] = SiteCardPanel.isShown
            out["siteCardTab"] = SiteCardPanel.shownTab.map { String($0.id.uuidString.prefix(8)).lowercased() } ?? ""
            out["siteCardFrames"] = SiteCardPanel.geometry(browser)
            // The row across the top: its tabs as laid out, the run shown
            // (narrower only when it scrolls), and whether it scrolls.
            out["topRun"] = ["tabs": Double(TabBar.laidOut), "run": Double(TabBar.runShown), "scrolls": TabBar.scrolls]
            out["tabEditing"] = browser.editingTab.map { String($0.uuidString.prefix(8)).lowercased() } ?? ""
            out["tabRenaming"] = browser.renamingTab
            // Each tab's own name, if it has been given one (Rename).
            out["tabNames"] = browser.tabs.map { $0.name ?? "" }
            // "Press Esc again to leave full screen", up over a page filling
            // the screen (Settings › General › Press Esc twice to leave full
            // screen).
            out["escapeReminder"] = FullScreenEscape.shared.showing
            // A page asking for the pointer (PointerLock): the last answer,
            // whether a page holds it, and whether "Press Esc to show your
            // pointer" is up.
            out["pointerLock"] = [
                "answered": PointerLock.shared.answered,
                "asked": PointerLock.shared.asked,
                "held": PointerLock.shared.page != nil,
                "hint": PointerLock.shared.showing,
            ]
            // Whether this Mac lets the browser use its passkeys at all — the
            // one-time permission macOS asks a browser other than Safari for.
            switch ASAuthorizationWebBrowserPublicKeyCredentialManager().authorizationStateForPlatformCredentials {
            case .authorized:
                out["passkeyAccess"] = "authorized"
            case .denied:
                out["passkeyAccess"] = "denied"
            default:
                out["passkeyAccess"] = "notDetermined"
            }
            out["dialogs"] = Dialogs.askedInTest
            out["asking"] = browser.asking
                .map { "\($0.host) \($0.wants)" + ($0.once ? " once" : "") + ($0.keeps ? "" : " unkept") } ?? ""
            out["locationAnswered"] = Browser.locationAnswered ?? ""
            out["passkeyAsks"] = Passkeys.asked
            out["handedOff"] = Browser.handedOff
            // Email links: compose pages opened, links handed on (Webmail.swift).
            out["mail"] = Mail.seen
            out["passkeyLast"] = Passkeys.last
            answer(out)

        case "press":
            // A key pressed on the app as a whole, through its event queue —
            // so its own shortcuts see it first, as they do a real press;
            // `key` goes straight to a page instead. Only on a SEARCH_PROBE run.
            guard Store.testing
            else {
                answer(["error": "press only works on a --test run — it would press keys in your browser"])
                return
            }
            guard let code = request["code"] as? Int, let chars = request["chars"] as? String
            else {
                answer(["error": "press needs a key code and the characters it types"])
                return
            }
            var flags: NSEvent.ModifierFlags = []
            for name in request["mods"] as? [String] ?? [] {
                switch name {
                case "cmd":
                    flags.insert(.command)
                case "shift":
                    flags.insert(.shift)
                case "ctrl":
                    flags.insert(.control)
                case "opt":
                    flags.insert(.option)
                // An arrow key's own flags, as the keyboard sends them.
                case "arrow":
                    flags.formUnion([.numericPad, .function])
                default:
                    break
                }
            }
            // "repeat": the press a key held down sends again and again.
            let repeats = (request["mods"] as? [String] ?? []).contains("repeat")
            // "window": "little", in the newest small window instead.
            // "sheet": to the question hanging from the window, as a key
            // typed while it is up goes to it.
            let number = request["window"] as? String == "little" || request["little"] as? Bool == true
                ? LittleWindow.all.last?.windowNumber ?? 0
                : (request["sheet"] as? Bool == true ? browser.window?.attachedSheet : nil)?.windowNumber
                ?? (browser.window ?? Links.window)?.windowNumber ?? 0
            // "letgo": the modifiers let go of, as a flags change with
            // none left, after the press.
            // A modifier pressed or released on its own (e.g. the numbers on
            // tabs): AppKit sends flagsChanged, not a character keyDown.
            let flagsOnly = request["flagsOnly"] as? Bool == true
            let types: [NSEvent.EventType]
            if flagsOnly {
                types = [.flagsChanged]
            } else if request["letgo"] as? Bool == true {
                types = [.keyDown, .keyUp, .flagsChanged]
            } else {
                types = [.keyDown, .keyUp]
            }
            for type in types {
                guard let event = NSEvent.keyEvent(
                    with: type,
                    location: .zero,
                    modifierFlags: type == .flagsChanged && !flagsOnly ? [] : flags,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: number,
                    context: nil,
                    characters: chars,
                    charactersIgnoringModifiers: chars,
                    isARepeat: repeats && type == .keyDown,
                    keyCode: UInt16(code)
                ) else {
                    continue
                }
                NSApp.postEvent(event, atStart: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                answer(["active": browser.active.map { String($0.id.uuidString.prefix(8)).lowercased() } ?? ""])
            }

        case "key":
            // Keys pressed on a tab, as real key events handed to its view —
            // for what the page does with them, and what comes back unused.
            // Only on a SEARCH_PROBE run: it types into a page.
            guard Store.testing
            else {
                answer(["error": "key only works on a --test run — it would type into your page"])
                return
            }
            guard let tab = find(request, in: browser),
                  let text = request["text"] as? String
            else {
                answer(missing(request))
                return
            }
            house(tab)
            let view = tab.web
            // As a click on the page leaves them (PageView.handedAsClick).
            PageView.handedAsClick = true
            view.window?.makeFirstResponder(view)
            PageView.handedAsClick = false
            let before = PageView.quieted
            // What WebKit sends back through the app because the page didn't
            // use it: a key press seen here again after it was handed over.
            var pressed: [NSEvent] = []
            var resent = 0
            let watch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if pressed.contains(where: { PageView.same($0, event) }) {
                    resent += 1
                }
                return event
            }
            // "code": one key by its code (51 is ⌫), with "mods" held:
            // shift, option, command, control.
            if let code = request["code"] as? Int {
                var flags: NSEvent.ModifierFlags = []
                for name in request["mods"] as? [String] ?? [] {
                    switch name {
                    case "shift":
                        flags.insert(.shift)
                    case "option":
                        flags.insert(.option)
                    case "command":
                        flags.insert(.command)
                    case "control":
                        flags.insert(.control)
                    default:
                        break
                    }
                }
                _ = PageHands.key(view, code: UInt16(code), characters: text, flags: flags) { pressed.append($0) }
            } else {
                PageHands.type(text, into: view) { pressed.append($0) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if let watch {
                    NSEvent.removeMonitor(watch)
                }
                answer(["typed": text, "sentBackUnused": resent, "quieted": PageView.quieted - before])
            }

        case "resize":
            // The window taken to another size in steps, a frame apart, the
            // way a hand drags its corner — for what that does to the title
            // bar. It moves the window, so only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "resize only works on a --test run — it would move your window"])
                return
            }
            guard let window = browser.window ?? Links.window,
                  let width = request["width"] as? Double,
                  let height = request["height"] as? Double
            else {
                answer(["error": "resize needs a width and a height"])
                return
            }
            let steps = max(1, request["steps"] as? Int ?? 12)
            let from = window.frame
            func step(_ n: Int) {
                let t = CGFloat(n) / CGFloat(steps)
                var frame = from
                frame.size.width = from.width + (CGFloat(width) - from.width) * t
                frame.size.height = from.height + (CGFloat(height) - from.height) * t
                frame.origin.y = from.maxY - frame.height
                window.setFrame(frame, display: true)
                if n < steps {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { step(n + 1) }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        answer([
                            "size": [Int(window.frame.width), Int(window.frame.height)],
                            "lights": Bench.lights(of: window),
                        ])
                    }
                }
            }
            step(1)

        case "hoversweep":
            // The pointer taken down the column's rows and back, one row a
            // frame, for what each crossing costs: how many rows were built
            // again, and how long each pass of the main run loop took
            // meanwhile, from waking to going back to sleep (the event,
            // SwiftUI's update, layout, Core Animation's commit). A hidden
            // probe's window gets no pointer, so each step calls the rows'
            // own hover answers, the one left and then the one entered, as
            // AppKit hands them over in one pass. Test runs only.
            guard Store.testing else {
                answer(["error": "hoversweep is for test runs"])
                return
            }
            guard let window = browser.window ?? Links.window, browser.prefs.sidebar else {
                answer(["error": "hoversweep needs the tabs down the side"])
                return
            }
            let prefs = browser.prefs
            // The rows on screen, top to bottom.
            let fit = Int((Double(window.frame.height) - Double(Metrics.strip) - 60) / (Double(prefs.sideRow) + 2))
            let order = browser.displayedTabs.map(\.id).filter { Bench.hoverRows[$0] != nil }
            let rows = max(1, min(request["rows"] as? Int ?? fit, fit, order.count))
            let interval = request["interval"] as? Double ?? 1.0 / 60
            let ids = Array(order.prefix(rows))
            let path = ids + ids.reversed().dropFirst()
            var under: Tab.ID?
            func send(_ id: Tab.ID?) {
                if let under, under != id {
                    Bench.hoverRows[under]?(false)
                }
                if let id, id != under {
                    Bench.hoverRows[id]?(true)
                }
                under = id
            }
            let clock = LoopClock()
            Bench.bodies = [:]
            clock.start()
            func walk(_ n: Int) {
                guard n < path.count else {
                    send(nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        clock.stop()
                        let crossings = path.count
                        answer([
                            "rows": rows,
                            "crossings": crossings,
                            "tabs": browser.tabs.count,
                            "bodies": Bench.bodies,
                            "crossingMs": LoopClock.summary(clock.marked),
                            "otherMs": LoopClock.summary(clock.unmarked),
                        ])
                    }
                    return
                }
                clock.mark()
                send(path[n])
                DispatchQueue.main.asyncAfter(deadline: .now() + interval) { walk(n + 1) }
            }
            walk(0)

        case "paceframes":
            guard Store.testing else {
                answer(["error": "paceframes is for test runs"])
                return
            }
            PaceFrames.run(browser, request, answer)

        case "foldframes":
            guard Store.testing else {
                answer(["error": "foldframes is for test runs"])
                return
            }
            FoldFrames.run(browser, request, answer)

        case "scrollframes":
            // A page flung up and down, frame by frame, in the staged window
            // or a bare WKWebView beside it (ScrollFrames.swift).
            guard Store.testing else {
                answer(["error": "scrollframes is for test runs"])
                return
            }
            ScrollFrames.run(browser, request, answer)

        case "foldtime":
            // ⌘S, timed: each pass of the main run loop for the next 0.7 s,
            // from waking to going back to sleep, with when it started after
            // the press, the page's width at its end, and the rows built in
            // it. The first pass is the press itself, whatever it costs
            // before the slide can start. Test runs only.
            guard Store.testing else {
                answer(["error": "foldtime is for test runs"])
                return
            }
            guard let web = browser.active?.built else {
                answer(["error": "foldtime needs a page on screen"])
                return
            }
            var passes: [[String: Any]] = []
            var woke: CFAbsoluteTime = 0
            var rows = 0
            // The window's buttons' slide, as Core Animation was given it:
            // the column's own motion in its terms (see Fold.slide).
            var lights: [String: Any]?
            // Where the column's rows are, across the window, as it slides:
            // the left edge of the views catching a middle click on each
            // row (MiddleClick), the column's only AppKit views.
            let frame = browser.window?.contentView?.superview
            func catches(in view: NSView) -> [NSView] {
                (String(describing: type(of: view)) == "Catch" ? [view] : []) + view.subviews.flatMap(catches)
            }
            func columnX() -> Any {
                guard let frame else {
                    return NSNull()
                }
                return catches(in: frame).map { Double($0.convert($0.bounds, to: nil).minX) }.min() ?? NSNull()
            }
            let pressed = CFAbsoluteTimeGetCurrent()
            let wake = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.afterWaiting.rawValue,
                true,
                CFIndex.min
            ) { _, _ in
                woke = CFAbsoluteTimeGetCurrent()
            }
            let sleep = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.beforeWaiting.rawValue,
                true,
                CFIndex.max
            ) { _, _ in
                let now = CFAbsoluteTimeGetCurrent()
                let start = woke > 0 ? woke : pressed
                let built = Bench.bodies["row", default: 0]
                passes.append([
                    "at": ((start - pressed) * 1000).rounded(),
                    "ms": ((now - start) * 10000).rounded() / 10,
                    "page": Double(web.frame.width),
                    "rows": built - rows,
                    "folded": browser.folded,
                    "away": browser.foldingAway,
                    "peeking": browser.peeking,
                    "column": columnX(),
                    "held": browser.fadeHeld,
                    // Covers over what the page has yet to draw (Browser.cover).
                    "covered": web.subviews.filter { $0 is FoldCover }.count,
                ])
                rows = built
                woke = 0
                if lights == nil, let slide = Fold.titlebar?.layer?.animation(forKey: "fold") {
                    lights = [
                        "kind": slide is CASpringAnimation ? "spring" : "eased",
                        "duration": slide.duration,
                        "path": (slide as? CABasicAnimation)?.keyPath ?? "",
                        "timing": slide.timingFunction.map { "\($0)" } ?? "",
                    ]
                }
            }
            for observer in [wake, sleep].compactMap({ $0 }) {
                CFRunLoopAddObserver(
                    CFRunLoopGetMain(),
                    observer,
                    .commonModes
                )
            }
            Bench.bodies = [:]
            Bench.foldCovers = 0
            // "reduceMotion": the Mac's Reduce Motion as this run should see
            // it (true, false, or null for the Mac's own), kept afterwards.
            if request.keys.contains("reduceMotion") {
                Motion.testReduceMotion = request["reduceMotion"] as? Bool
            }
            let before = Double(web.frame.width)
            browser.toggleFold()
            // "twice": ⌘S again at once, while the page takes its room.
            if request["twice"] as? Bool == true {
                browser.toggleFold()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                for observer in [wake, sleep].compactMap({ $0 }) {
                    CFRunLoopRemoveObserver(
                        CFRunLoopGetMain(),
                        observer,
                        .commonModes
                    )
                }
                answer([
                    "folded": browser.folded,
                    "pageBefore": before,
                    "passes": passes,
                    "lights": lights ?? NSNull(),
                    "slides": browser.prefs.slidesColumn,
                    "covers": Bench.foldCovers,
                    "coveredAfter": web.subviews.filter { $0 is FoldCover }.count,
                ])
            }

        case "selecttime":
            // Two tabs picked in turn, the way a click picks one and then the
            // other: what the model does, then the window's layout and its
            // drawing, apart. The two have pages already built, so nothing
            // here is a page being made. Test runs only.
            guard Store.testing else {
                answer(["error": "selecttime is for test runs"])
                return
            }
            guard let window = browser.window else {
                answer(["error": "selecttime needs a window"])
                return
            }
            let awake = browser.tabs.filter { $0.built != nil }
            guard awake.count >= 2 else {
                answer(["error": "selecttime needs two pages built"])
                return
            }
            let picks = min(400, request["picks"] as? Int ?? 20)
            let before = Bench.bodies["row", default: 0]
            var times: [Double] = []
            var models: [Double] = []
            var layouts: [Double] = []
            for step in 0..<picks {
                let tab = awake[step % 2]
                let start = CFAbsoluteTimeGetCurrent()
                browser.select(tab)
                let modelled = CFAbsoluteTimeGetCurrent()
                window.contentView?.layoutSubtreeIfNeeded()
                let laid = CFAbsoluteTimeGetCurrent()
                window.displayIfNeeded()
                models.append((modelled - start) * 1000)
                layouts.append((laid - modelled) * 1000)
                times.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            }
            let sorted = times.sorted()
            let model = models.sorted()
            let laid = layouts.sorted()
            answer([
                "picks": times.count,
                "tabs": browser.tabs.count,
                "p50": (sorted[sorted.count / 2] * 10).rounded() / 10,
                "max": (sorted.last! * 10).rounded() / 10,
                "total": (times.reduce(0, +) * 10).rounded() / 10,
                "modelP50": (model[model.count / 2] * 10).rounded() / 10,
                "laidP50": (laid[laid.count / 2] * 10).rounded() / 10,
                "drawnP50": ((sorted[sorted.count / 2] - model[model.count / 2] - laid[laid.count / 2]) * 10)
                    .rounded() / 10,
                "rows": Bench.bodies["row", default: 0] - before,
            ])

        case "movetime":
            // A tab moved among the loose rows, over and over, the way a
            // carried row reorders as it passes another: what one move costs
            // the main thread, and how many rows are built for it. Test runs
            // only.
            guard Store.testing else {
                answer(["error": "movetime is for test runs"])
                return
            }
            guard let window = browser.window, browser.tabs.count > 4 else {
                answer(["error": "movetime needs a window and tabs"])
                return
            }
            let loose = browser.tabs.filter { $0.pin == nil }
            guard loose.count > 2 else {
                answer(["error": "movetime needs loose tabs"])
                return
            }
            let tab = loose[1]
            // "via": "pin" moves it through the pins' own call (Browser.move),
            // "place": no model move at all, only the layout, "dirty": the
            // window told and nothing moved at all. "moves" sets how many,
            // "reduceMotion" whether the springs run.
            let via = request["via"] as? String
            let count = min(4000, request["moves"] as? Int ?? 20)
            if request.keys.contains("reduceMotion") {
                Motion.testReduceMotion = request["reduceMotion"] as? Bool
            }
            let before = Bench.bodies["row", default: 0]
            var times: [Double] = []
            var models: [Double] = []
            for step in 0..<count {
                let to = step % 2 == 0 ? loose.count - 1 : 0
                let start = CFAbsoluteTimeGetCurrent()
                if via != "place" {
                    if via == "dirty" {
                        browser.objectWillChange.send()
                    } else if via == "pin" {
                        browser.move(tab, to: step % 2 == 0 ? browser.tabs.count - 1 : 0)
                    } else {
                        browser.moveDisplayedTab(tab, to: to + browser.pinnedCount)
                    }
                }
                let modelled = CFAbsoluteTimeGetCurrent()
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                models.append((modelled - start) * 1000)
                times.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            }
            let sorted = times.sorted()
            let model = models.sorted()
            answer([
                "moves": times.count,
                "p50": (sorted[sorted.count / 2] * 10).rounded() / 10,
                "max": (sorted.last! * 10).rounded() / 10,
                "total": (times.reduce(0, +) * 10).rounded() / 10,
                "modelP50": (model[model.count / 2] * 10).rounded() / 10,
                "layoutP50": ((sorted[sorted.count / 2] - model[model.count / 2]) * 10).rounded() / 10,
                "rows": Bench.bodies["row", default: 0] - before,
            ])

        case "bodies":
            // How many times each counted body was drawn (Bench.count) since
            // the last ask, and cleared. Test runs only.
            guard Store.testing else {
                answer(["error": "bodies is for test runs"])
                return
            }
            let counts = Bench.bodies
            Bench.bodies = [:]
            answer(["bodies": counts])

        case "perfwatch":
            // Tests/perf_many_tabs.py: the main run loop's passes for
            // `seconds`, summed up, with the app's CPU over them, what is
            // built and alive, and PerfLog's record from the launch on.
            // Test runs only.
            guard Store.testing else {
                answer(["error": "perfwatch is for test runs"])
                return
            }
            let seconds = min(20, request["seconds"] as? Double ?? 3)
            let cpu0 = PerfLog.cpuMs()
            let done = Bench.timePasses(for: seconds, from: CFAbsoluteTimeGetCurrent())
            done { passes in
                let pages = Web.pages.allObjects
                let pids = Set(pages.compactMap { $0.value(forKey: "_webProcessIdentifier") as? Int }.filter { $0 > 0 })
                let ask: (NSObject?, String) -> Int = { object, name in
                    guard let object, object.responds(to: NSSelectorFromString(name)) else {
                        return 0
                    }
                    return object.value(forKey: name) as? Int ?? 0
                }
                var out = PerfLog.summary(passes)
                out["cpuMs"] = ((PerfLog.cpuMs() - cpu0) * 10).rounded() / 10
                out["seconds"] = seconds
                out["webPids"] = pids.sorted()
                out["gpu"] = pages.map { ask($0, "_gpuProcessIdentifier") }.first { $0 > 0 } ?? 0
                out["network"] = pages.map { ask($0.configuration.websiteDataStore, "_networkProcessIdentifier") }
                    .first { $0 > 0 } ?? 0
                out["tabs"] = browser.tabs.count
                out["inRows"] = Browsers.all.reduce(0) { $0 + $1.tabs.count + $1.parkedTabs.count }
                out["built"] = Browsers.all
                    .reduce(0) { $0 + ($1.tabs + $1.parkedTabs).filter { $0.built != nil }.count }
                out["asleep"] = Browsers.all.reduce(0) { $0 + ($1.tabs + $1.parkedTabs).filter { $0.asleep }.count }
                out["log"] = PerfLog.state()
                answer(out)
            }

        case "perftimed":
            // Another bench command ("inner"), with the main run loop's
            // passes from just before it for `seconds`: how long the call
            // held the main thread, and what it set off after. Test runs only.
            guard Store.testing else {
                answer(["error": "perftimed is for test runs"])
                return
            }
            guard let inner = request["inner"] as? [String: Any] else {
                answer(["error": "perftimed needs inner"])
                return
            }
            let seconds = min(10, request["seconds"] as? Double ?? 0.8)
            let cpu0 = PerfLog.cpuMs()
            let start = CFAbsoluteTimeGetCurrent()
            let done = Bench.timePasses(for: seconds, from: start)
            var reply: [String: Any] = [:]
            var call = 0.0
            handle(inner) { r in
                reply = r
                call = ((CFAbsoluteTimeGetCurrent() - start) * 10000).rounded() / 10
            }
            done { passes in
                var out = PerfLog.summary(passes)
                out["callMs"] = call
                out["cpuMs"] = ((PerfLog.cpuMs() - cpu0) * 10).rounded() / 10
                out["reply"] = reply
                answer(out)
            }

        case "perfkeyspace":
            // A space switch from the keyboard, timed from the key press until
            // the space is taken (landedMs), its page is in the window
            // (pageMs) and the column has stopped working (settledMs: the end
            // of the last pass over 4 ms), within `seconds`. "index": ⌃N
            // (⌘N with "cmd") posted through the app's event queue as `press`
            // does, so the menus' key equivalents see it; "step": ±1, Next or
            // Previous Space as its command runs it (no key by default).
            // "glide": the slide a window on screen makes. Test runs only.
            guard Store.testing else {
                answer(["error": "perfkeyspace is for test runs"])
                return
            }
            let seconds = min(10, request["seconds"] as? Double ?? 2)
            let from = browser.spaceID
            let start = CFAbsoluteTimeGetCurrent()
            var landed: Double?, page: Double?, ahead: Double?, settled = 0.0, longest = 0.0, busy = 0.0,
                woke: CFAbsoluteTime = 0
            let ms = { (t: CFAbsoluteTime) in ((t - start) * 10000).rounded() / 10 }
            let wake = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.afterWaiting.rawValue,
                true,
                CFIndex.min
            ) { _, _ in
                woke = CFAbsoluteTimeGetCurrent()
            }
            let sleep = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.beforeWaiting.rawValue,
                true,
                CFIndex.max
            ) { _, _ in
                let now = CFAbsoluteTimeGetCurrent()
                let began = woke > 0 ? woke : start
                let pass = (now - began) * 1000
                busy += pass
                longest = max(longest, pass)
                if pass > 4 {
                    settled = ms(now)
                }
                woke = 0
                MainActor.assumeIsolated {
                    if landed == nil, browser.spaceID != from {
                        landed = ms(now)
                    }
                    // The new space's page on the stage ahead of its rows (a slide), or with them.
                    if ahead == nil, browser.pageAhead != nil || landed != nil {
                        ahead = ms(now)
                    }
                    if landed != nil,
                       page == nil,
                       let web = browser.active?.built,
                       web.window === browser.window,
                       !web.isHiddenOrHasHiddenAncestor {
                        page = ms(now)
                    }
                }
            }
            let observers = [wake, sleep].compactMap { $0 }
            for o in observers {
                CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
            }
            SpaceSwipe.glidesHidden = request["glide"] as? Bool ?? false
            if let step = request["step"] as? Int {
                browser.stepSpace(step)
            } else if let code = request["code"] as? Int, let chars = request["chars"] as? String {
                // Any key, as `press` posts it: Next / Previous Space on a
                // key of its own, the way a person runs it.
                var flags: NSEvent.ModifierFlags = []
                for name in request["mods"] as? [String] ?? [] {
                    switch name {
                    case "cmd":
                        flags.insert(.command)
                    case "shift":
                        flags.insert(.shift)
                    case "ctrl":
                        flags.insert(.control)
                    case "opt":
                        flags.insert(.option)
                    default:
                        break
                    }
                }
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(
                        with: type,
                        location: .zero,
                        modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: browser.window?.windowNumber ?? 0,
                        context: nil,
                        characters: chars,
                        charactersIgnoringModifiers: chars,
                        isARepeat: false,
                        keyCode: UInt16(code)
                    ) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
            } else {
                let n = max(1, min(9, request["index"] as? Int ?? 2))
                let codes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
                let flags: NSEvent.ModifierFlags = request["cmd"] as? Bool == true ? .command : .control
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(
                        with: type,
                        location: .zero,
                        modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: browser.window?.windowNumber ?? 0,
                        context: nil,
                        characters: "\(n)",
                        charactersIgnoringModifiers: "\(n)",
                        isARepeat: false,
                        keyCode: codes[n - 1]
                    ) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                SpaceSwipe.glidesHidden = false
                for o in observers {
                    CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes)
                }
                answer([
                    "landedMs": landed.map { $0 as Any } ?? NSNull(),
                    "pageMs": page.map { $0 as Any } ?? NSNull(),
                    "aheadMs": ahead.map { $0 as Any } ?? NSNull(),
                    "settledMs": settled,
                    "longestMs": (longest * 10).rounded() / 10,
                    "busyMs": (busy * 10).rounded() / 10,
                    "space": browser.space.name,
                    "tabs": browser.tabs.count,
                ])
            }

        case "perfselect":
            // The Nth tab of the row (loose or pinned, as the row has them)
            // picked, timed as perftimed times a command. Test runs only.
            guard Store.testing else {
                answer(["error": "perfselect is for test runs"])
                return
            }
            let index = request["index"] as? Int ?? 0
            guard browser.tabs.indices.contains(index) else {
                answer([
                    "error": "no tab \(index)",
                    "tabs": browser.tabs.count,
                ])
                return
            }
            let tab = browser.tabs[index]
            let wasBuilt = tab.built != nil
            let seconds = min(10, request["seconds"] as? Double ?? 0.8)
            let cpu0 = PerfLog.cpuMs()
            let start = CFAbsoluteTimeGetCurrent()
            let done = Bench.timePasses(for: seconds, from: start)
            browser.select(tab)
            let call = ((CFAbsoluteTimeGetCurrent() - start) * 10000).rounded() / 10
            done { passes in
                var out = PerfLog.summary(passes)
                out["callMs"] = call
                out["cpuMs"] = ((PerfLog.cpuMs() - cpu0) * 10).rounded() / 10
                out["wasBuilt"] = wasBuilt
                out["pinned"] = tab.pin != nil
                answer(out)
            }

        case "spacetime":
            // ⌃N to the Nth space, timed as foldtime times ⌘S: the switch
            // itself, then each pass of the main run loop for the next 1.8 s
            // (a slide lands a moment after its rows stop), with the rows
            // built in it. Test runs only.
            guard Store.testing else {
                answer(["error": "spacetime is for test runs"])
                return
            }
            let index = (request["index"] as? Int ?? 1) - 1
            guard browser.spaces.indices.contains(index) else {
                answer(["error": "no space \(index + 1)"])
                return
            }
            let pressed = CFAbsoluteTimeGetCurrent()
            let done = Bench.timePasses(for: 1.8, from: pressed, watching: browser)
            // "glide": slid in as on screen, where a hidden window switches at once.
            SpaceSwipe.glidesHidden = request["glide"] as? Bool ?? false
            browser.switchSpace(index: index)
            SpaceSwipe.glidesHidden = false
            let call = ((CFAbsoluteTimeGetCurrent() - pressed) * 10000).rounded() / 10
            done { passes in
                answer(["space": browser.space.name, "tabs": browser.tabs.count, "callMs": call, "passes": passes])
            }

        case "swipetime":
            // Two fingers sideways over the column, as "space swipe" moves
            // them but a frame apart ("steps" moves "every" seconds apart),
            // then let go: each pass of the main run loop from the first
            // move until 1.5 s after the fingers let go (the space lands a
            // moment after its rows stop), with the rows built in it. Test
            // runs only.
            guard Store.testing else {
                answer(["error": "swipetime is for test runs"])
                return
            }
            let dx = request["dx"] as? Double ?? -200
            let steps = max(1, request["steps"] as? Int ?? 12)
            let every = request["every"] as? Double ?? 1.0 / 60
            let from = browser.spaceID
            let start = CFAbsoluteTimeGetCurrent()
            let done = Bench.timePasses(for: Double(steps) * every + 1.5, from: start, watching: browser)
            SpaceSwipe.shared.start(for: browser)
            SpaceSwipe.shared.began()
            func step(_ n: Int) {
                guard n < steps else {
                    // Where the rows coming in were drawn, as the fingers let go.
                    let previews = browser.mapScrolled
                    SpaceSwipe.shared.ended()
                    done { passes in
                        answer([
                            "landed": browser.spaceID != from,
                            "space": browser.space.name,
                            "tabs": browser.tabs.count,
                            "passes": passes,
                            "preview": previews[browser.spaceID].map(Double.init) as Any,
                        ])
                    }
                    return
                }
                SpaceSwipe.shared.moved(along: dx / Double(steps))
                DispatchQueue.main.asyncAfter(deadline: .now() + every) { step(n + 1) }
            }
            step(0)

        case "spacenotch":
            // One notch of a mouse wheel over the tabs (DX sideways in the
            // column, DY in the bar across the top), a line at a time, as a
            // wheel sends it, read by the swipe as the real one is. Back:
            // whether it was taken, and the space and the card after.
            guard Store.testing else {
                answer(["error": "spacenotch is for test runs"])
                return
            }
            guard let window = browser.window else {
                answer(["error": "no window"])
                return
            }
            let dx = Int32(request["dx"] as? Int ?? -1), dy = Int32(request["dy"] as? Int ?? 0)
            SpaceSwipe.shared.start(for: browser)
            let inWindow = browser.prefs.sidebar
                ? NSPoint(x: min(60, browser.prefs.columnWidth / 2), y: window.frame.height / 2)
                : NSPoint(x: window.frame.width / 2, y: window.frame.height - Metrics.strip / 2)
            // COUNT notches EVERY seconds apart, as a wheel turned on sends
            // them; with POINTS, each a step of that many points with no
            // phase, as a wheel smoothed by its driver (Logi Options+) does.
            let count = max(1, request["count"] as? Int ?? 1)
            let every = request["every"] as? Double ?? 0.1
            let points = request["points"] as? Double
            // PEN: a tablet pen's pan instead (PenPan), the pen near the
            // tablet for the run; INVERTED: macOS's natural scrolling on for
            // it, as the event says (isDirectionInvertedFromDevice).
            let pen = request["pen"] as? Bool ?? false
            let inverted = request["inverted"] as? Bool ?? false
            if pen {
                PenPan.near = true
            }
            func notch() -> NSEvent? {
                guard let points else {
                    guard let cg = CGEvent(
                        scrollWheelEvent2Source: nil,
                        units: .line,
                        wheelCount: 2,
                        wheel1: dy,
                        wheel2: dx,
                        wheel3: 0
                    ) else {
                        return nil
                    }
                    if inverted {
                        cg.setIntegerValueField(CGEventField(rawValue: 137)!, value: 1)
                    }
                    return NSEvent(cgEvent: cg)
                }
                let x = Double(dx.signum()) * points, y = Double(dy.signum()) * points
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: 0,
                    wheel2: 0,
                    wheel3: 0
                ) else {
                    return nil
                }
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(y))
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(x))
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: x)
                if inverted {
                    cg.setIntegerValueField(CGEventField(rawValue: 137)!, value: 1)
                }
                return NSEvent(cgEvent: cg)
            }
            guard let first = notch() else {
                answer(["error": "no wheel event"])
                return
            }
            var taken = 0
            for n in 0..<count {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * every) {
                    if let event = n == 0 ? first : notch(),
                       SpaceSwipe.shared.feed(event, in: window, at: inWindow) {
                        taken += 1
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(count - 1) * every + 0.8) {
                if pen {
                    PenPan.near = false
                }
                answer([
                    "taken": count == 1 ? (taken == 1) as Any : taken as Any,
                    "precise": first.hasPreciseScrollingDeltas,
                    "space": browser.space.name,
                    "index": browser.spaces.firstIndex { $0.id == browser.spaceID } ?? -1,
                    "making": browser.makingSpace,
                ])
            }

        case "spacestroke":
            // One stroke of two fingers over the tabs (DX sideways, DY up or
            // down for the bar across the top), as the
            // trackpad sends it: may-begin, began, DX points in STEPS moves
            // over MS milliseconds, ended, and GLIDE momentum events after,
            // each read by the swipe as the real ones are (SpaceSwipe.feed).
            // Back: the rows' place and the space every 1/120 s until 2 s
            // after, how many slides set off, and which events were taken.
            // Test runs only.
            guard Store.testing else {
                answer(["error": "spacestroke is for test runs"])
                return
            }
            guard let window = browser.window else {
                answer(["error": "no window"])
                return
            }
            let dx = request["dx"] as? Double ?? -120
            let dy = request["dy"] as? Double ?? 0
            let steps = max(2, request["steps"] as? Int ?? 10)
            let ms = max(1, request["ms"] as? Double ?? 150)
            let glide = request["glide"] as? Int ?? 40
            let every = request["glideEvery"] as? Double ?? 1.0 / 60
            // A swipe between pages told this long after the glide's last
            // event, as the trackpad's settings can send one for the stroke.
            let swipeAfter = request["swipeAfter"] as? Double
            SpaceSwipe.shared.start(for: browser)
            // Over the column, halfway down; or over the bar across the top;
            // or, "overField", over the middle of the field being typed in.
            var inWindow = browser.prefs.sidebar
                ? NSPoint(x: min(60, browser.prefs.columnWidth / 2), y: window.frame.height / 2)
                : NSPoint(x: window.frame.width / 2, y: window.frame.height - Metrics.strip / 2)
            if request["overField"] as? Bool == true {
                guard let editor = window.firstResponder as? NSTextView, let field = editor.delegate as? NSTextField
                else {
                    answer(["error": "no field is being typed in"])
                    return
                }
                let box = field.convert(field.bounds, to: nil)
                inWindow = NSPoint(x: box.midX, y: box.midY)
            }
            var taken: [String] = []
            func send(_ phase: Int64, _ momentum: Int64, _ x: Double, _ y: Double = 0) {
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: Int32(y),
                    wheel2: Int32(x),
                    wheel3: 0
                ) else {
                    return
                }
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(y))
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: x)
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(x))
                guard let event = NSEvent(cgEvent: cg) else {
                    return
                }
                let kept = SpaceSwipe.shared.feed(event, in: window, at: inWindow)
                taken.append("\(phase)/\(momentum):\(kept ? "taken" : "let")")
            }
            let starts = SwipeGlide.started
            let index = { (id: UUID?) -> Int in id.flatMap { id in browser.spaces.firstIndex { $0.id == id } } ?? -1 }
            var samples: [[Double]] = []
            let began = CACurrentMediaTime()
            let total = ms / 1000 + Double(glide) * every + 2
            // The look a window's wash draws most of: its colour's number,
            // 0 for none, 99 for a gradient.
            let drawn = { (b: Browser) -> Double in
                let look = b.washMix.now.map { $0.amount >= 0.5 ? $0.toward : $0.from } ?? b.chromeWash
                switch look {
                case .colour(let n)?:
                    return Double(n)
                case .gradient?:
                    return 99
                case nil:
                    return 0
                }
            }
            // How much of the Home background lies behind a window's chrome.
            let home = { (b: Browser) -> Double in b.washMix.now?.homeShare ?? (b.homeBehindChrome ? 1 : 0) }
            let sampler = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
                MainActor.assumeIsolated {
                    // Then the colour drawn: the space the wash is of, and
                    // while a swipe mixes two (WashMix) the space each look
                    // is first worn by and how far from the one to the other
                    // (-1 for no mix).
                    let worn = { (look: SpaceLook?) -> Double in
                        Double(browser.spaces.firstIndex { $0.look == look } ?? -1)
                    }
                    let mix = browser.washMix.now
                    samples.append([
                        CACurrentMediaTime() - began,
                        Double(browser.spaceSwipe),
                        Double(index(browser.spaceID)),
                        Double(index(browser.spaceComing)),
                        Double(index(browser.washSpace.id)),
                        mix.map { worn($0.from) } ?? -1,
                        mix.map { worn($0.toward) } ?? -1,
                        mix.map { Double($0.amount) } ?? -1,
                        drawn(browser),
                        Browsers.front === browser ? 1 : 0,
                        Browsers.front.map(drawn) ?? -1,
                        home(browser),
                        Browsers.front.map(home) ?? -1,
                    ])
                }
            }
            RunLoop.main.add(sampler, forMode: .common)
            send(128, 0, 0)
            send(1, 0, 0)
            let each = ms / 1000 / Double(steps)
            for n in 1...steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + each * Double(n)) {
                    send(2, 0, dx / Double(steps), dy / Double(steps))
                    if n == steps {
                        send(4, 0, 0)
                    }
                }
            }
            for n in 0..<glide {
                DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000 + every * Double(n + 1)) {
                    let k = pow(0.9, Double(n + 1))
                    send(0, n == 0 ? 1 : (n == glide - 1 ? 3 : 2), dx / Double(steps) * k, dy / Double(steps) * k)
                }
            }
            // A second stroke, "then" points along, begun "thenAfter"
            // seconds after the first let go: the hand going on before the
            // rows it sent have arrived.
            if let then = request["then"] as? Double {
                let after = ms / 1000 + (request["thenAfter"] as? Double ?? 0.05)
                DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                    send(128, 0, 0)
                    send(1, 0, 0)
                }
                for n in 1...10 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + after + Double(n) / 60) {
                        send(2, 0, then / 10)
                        if n == 10 {
                            send(4, 0, 0)
                        }
                    }
                }
            }
            if let swipeAfter {
                DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000 + every * Double(glide) + swipeAfter) {
                    guard let cg = CGEvent(
                              scrollWheelEvent2Source: nil,
                              units: .pixel,
                              wheelCount: 1,
                              wheel1: 0,
                              wheel2: 0,
                              wheel3: 0
                          ),
                          let carrier = NSEvent(cgEvent: cg) else {
                        return
                    }
                    let kept = SpaceSwipe.shared.feedSwipe(
                        dx < 0 || dy < 0 ? -1 : 1,
                        carrier: carrier,
                        in: window,
                        at: inWindow
                    )
                    taken.append("swipe:\(kept ? "taken" : "let")")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + total + (swipeAfter ?? 0)) {
                sampler.invalidate()
                answer([
                    "slides": SwipeGlide.started - starts,
                    "samples": samples,
                    "events": taken,
                    "making": browser.makingSpace,
                    "space": index(browser.spaceID),
                    "width": Double(SpaceSwipe.page(browser)),
                ])
            }

        case "edgetime":
            // The column's edge taken from one width to another a frame at a
            // time ("steps" of "every" seconds), as a hand drags it: each
            // pass of the main run loop until 0.8 s after. Test runs only.
            guard Store.testing else {
                answer(["error": "edgetime is for test runs"])
                return
            }
            let from = request["from"] as? Double ?? 340
            let to = request["to"] as? Double ?? 220
            let steps = max(1, request["steps"] as? Int ?? 60)
            let every = request["every"] as? Double ?? 1.0 / 60
            let held = request["held"] as? Bool ?? true
            browser.prefs.sideWidth = CGFloat(from)
            let start = CFAbsoluteTimeGetCurrent()
            let done = Bench.timePasses(for: Double(steps) * every + 0.8, from: start, watching: browser)
            // Where the page in front is drawn at each step, and its window's
            // width: the page's ends against the column's edge and the far one.
            var drawn: [[String: Double]] = []
            func look(_ width: CGFloat?) {
                guard let web = browser.active?.web, let window = web.window else {
                    return
                }
                let frame = web.convert(web.bounds, to: nil)
                drawn.append([
                    "edge": Double(width ?? browser.prefs.columnWidth),
                    "minX": Double(frame.minX),
                    "maxX": Double(frame.maxX),
                    "window": Double(window.frame.width),
                ])
            }
            func step(_ n: Int) {
                guard n <= steps else {
                    if held {
                        NotificationCenter.default.post(name: Bench.edgeHeld, object: nil)
                        browser.prefs.sideWidth = CGFloat(to)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { look(nil) }
                    done { passes in answer(["passes": passes, "drawn": drawn]) }
                    return
                }
                if n > 1 {
                    look(CGFloat(from + (to - from) * Double(n - 1) / Double(steps)))
                }
                let width = CGFloat(from + (to - from) * Double(n) / Double(steps))
                if held {
                    NotificationCenter.default.post(name: Bench.edgeHeld, object: width)
                } else {
                    browser.prefs.sideWidth = width
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + every) { step(n + 1) }
            }
            step(1)

        case "bookmarksweep":
            // Bookmarks kept and then let go, one a frame, as the star or a
            // folder's menu would: how many rows of the column and how many
            // bookmarks bars were built again along the way, and how long
            // each pass of the main run loop carrying an edit took. Test
            // runs only: it writes the world's bookmarks.
            guard Store.testing else {
                answer(["error": "bookmarksweep is for test runs"])
                return
            }
            let count = request["count"] as? Int ?? 10
            let interval = request["interval"] as? Double ?? 1.0 / 60
            let urls = (0..<count).compactMap { URL(string: "https://bookmarksweep.test/\($0)") }
            var made: [Bookmark.ID] = []
            let clock = LoopClock()
            Bench.bodies = [:]
            clock.start()
            func edit(_ n: Int) {
                guard n < urls.count * 2 else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        clock.stop()
                        answer([
                            "edits": urls.count * 2,
                            "tabs": browser.tabs.count,
                            "bodies": Bench.bodies,
                            "left": browser.bookmarks.count,
                            "editMs": LoopClock.summary(clock.marked),
                            "otherMs": LoopClock.summary(clock.unmarked),
                        ])
                    }
                    return
                }
                clock.mark()
                if n < urls.count {
                    if let kept = browser.bookmarks.add(urls[n], title: "Sweep \(n)") {
                        made.append(kept.id)
                    }
                } else {
                    if n - urls.count < made.count {
                        browser.bookmarks.remove(made[n - urls.count])
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + interval) { edit(n + 1) }
            }
            edit(0)

        case "mail":
            // Search's own Send Feedback, as its button sends it, and what
            // email links did (Webmail.swift). Only on a SEARCH_PROBE run:
            // with no webmail chosen it would open the Mac's mail app.
            guard Store.testing else {
                answer(["error": "mail only works on a --test run"])
                return
            }
            if request["action"] as? String == "feedback" {
                Links.writeFeedback()
            }
            answer(["seen": Mail.seen, "webmail": browser.prefs.webmail.rawValue])

        case "keeppage":
            // The page on screen kept, or let go ("keep": false), on the
            // bookmarks alone, as the Bookmarks panel does it: nothing else
            // of the browser changes. Then the Bookmarks menu's items as it
            // would open, a moment later, and how many times the bookmarks
            // bar was built meanwhile. Test runs only: it writes the world's
            // bookmarks.
            guard Store.testing else {
                answer(["error": "keeppage is for test runs"])
                return
            }
            guard let tab = browser.active, let url = tab.address else {
                answer(["error": "no page on screen"])
                return
            }
            Bench.bodies = [:]
            if request["keep"] as? Bool == false {
                if let kept = browser.bookmarks.bookmark(for: url) {
                    browser.bookmarks.remove(kept.id)
                }
            } else {
                _ = browser.bookmarks.add(url, title: tab.title)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let menu = NSApp.mainMenu?.items.first { $0.title == "Bookmarks" }?.submenu
                if let menu {
                    menu.delegate?.menuNeedsUpdate?(menu)
                }
                answer([
                    "kept": browser.pageKept,
                    "items": menu?.items.prefix(2).map(\.title) ?? [],
                    "bar": Bench.bodies["bar"] ?? 0,
                ])
            }

        case "pointer":
            // What a page's own tracking areas hand their owners as the
            // pointer goes over it — a move, or the pointer coming in — and a
            // press, at a point of the window from its top-left, straight to
            // the page's view whatever lies over it there (see PageView's
            // covered). The window never sees them, the probe being hidden.
            // Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "pointer only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser),
                  let web = tab.built,
                  let window = web.window,
                  let x = request["x"] as? Double,
                  let y = request["y"] as? Double
            else {
                answer(["error": "pointer needs a tab's id, an x and a y"])
                return
            }
            let point = NSPoint(x: x, y: Double(window.frame.height) - y)
            let stamp = ProcessInfo.processInfo.systemUptime
            func mouse(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(
                    with: type,
                    location: point,
                    modifierFlags: [],
                    timestamp: stamp,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 0,
                    clickCount: type == .mouseMoved ? 0 : 1,
                    pressure: type == .leftMouseDown ? 1 : 0
                )
            }
            // A move or an entry goes where AppKit sends it: to the owner of
            // each of the page's tracking areas that asked for it, which for
            // WebKit's own is not the view (see PointerGate).
            func track(_ option: NSTrackingArea.Options, _ selector: Selector, _ event: NSEvent) {
                for area in web.trackingAreas where area.options.contains(option) {
                    if let owner = area.owner as? NSObject, owner.responds(to: selector) {
                        _ = owner.perform(
                            selector,
                            with: event
                        )
                    }
                }
            }
            switch request["what"] as? String ?? "move" {
            case "press":
                if let down = mouse(.leftMouseDown) {
                    web.mouseDown(with: down)
                }
                if let up = mouse(.leftMouseUp) {
                    web.mouseUp(with: up)
                }
            case "enter":
                if let entered = NSEvent.enterExitEvent(
                    with: .mouseEntered,
                    location: point,
                    modifierFlags: [],
                    timestamp: stamp,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 0,
                    trackingNumber: 0,
                    userData: nil
                ) {
                    track(.mouseEnteredAndExited, #selector(NSResponder.mouseEntered(with:)), entered)
                }
            default:
                if let moved = mouse(.mouseMoved) {
                    track(.mouseMoved, #selector(NSResponder.mouseMoved(with:)), moved)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                // "covered": the page took it as under cover, and heard nothing.
                answer([
                    "peek": browser.peekTab?.address?.absoluteString ?? "",
                    "peeking": browser.peeking,
                    "covered": web.covered,
                    "ungated": web.trackingAreas.filter { $0.owner !== web && !($0.owner is PointerGate) }.count,
                ])
            }

        case "edgeask":
            // What the hidden column's edge asks the page under a point of
            // the window (from its top-left) before it comes (EdgeAsk, idea
            // 1308): true, the page has something to press there.
            guard Store.testing else {
                answer(["error": "edgeask only works on a --test run"])
                return
            }
            guard let window = browser.window, let x = request["x"] as? Double, let y = request["y"] as? Double
            else {
                answer(["error": "edgeask needs an x and a y"])
                return
            }
            let point = NSPoint(x: x, y: Double(window.frame.height) - y)
            EdgeAsk.ask(window, at: point)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                answer(["pages": EdgeAsk.pageHas(window, at: point).map { $0 as Any } ?? NSNull()])
            }

        case "loadingline":
            // The line along the page's top while it loads (idea 269, #1650):
            // each one in the window, whether it shows, how far along, and
            // where, in the window's points from its top left.
            guard let window = browser.window, let root = window.contentView else {
                answer(["error": "no window"])
                return
            }
            var lines: [[String: Any]] = []
            func walk(_ view: NSView) {
                if let line = view as? LoadingLine.LineView {
                    let f = line.convert(line.bounds, to: nil)
                    lines.append([
                        "shown": line.shown,
                        "fraction": line.fraction,
                        "frame": [f.minX, window.frame.height - f.maxY, f.width, f.height],
                    ])
                }
                view.subviews.forEach(walk)
            }
            walk(root)
            answer(["lines": lines, "folded": browser.folded, "sidebar": browser.prefs.sidebar])

        case "hit":
            // What a press at a point of the window lands on, and whether
            // AppKit would carry the window off on a drag from there — the
            // question behind a tab that moved the window instead of itself.
            // Only looked at, unless asked for a double-click.
            guard let window = browser.window ?? Links.window,
                  let x = request["x"] as? Double,
                  let y = request["y"] as? Double,
                  let frame = window.contentView?.superview
            else {
                answer(["error": "hit needs an x and a y"])
                return
            }
            let point = NSPoint(x: x, y: Double(window.frame.height) - y)
            let hit = frame.hitTest(frame.convert(point, from: nil))
            let left = request["click"] as? Bool == true
            if request["middle"] as? Bool == true || left {
                // The middle button pressed and let go there — or, "click",
                // the left one, "command": true with ⌘ held. A probe's window
                // is hidden and takes no events through the app, so they are
                // handed to the view that catches them over the tabs and the
                // bookmarks bar (MiddleClick in TabBar.swift), the topmost
                // there that would take them, as its hitTest judges. A left
                // click none takes goes to what is under it, a folder's own
                // tap (its menu), which a hidden window's events never reach:
                // "caught": false says so, and nothing is sent.
                guard Store.testing else {
                    answer(["error": "hit … middle/click only works on a --test run"])
                    return
                }
                let flags: NSEvent.ModifierFlags = request["command"] as? Bool == true ? .command : []
                let (down, up): (NSEvent.EventType, NSEvent.EventType) = left ? (.leftMouseDown, .leftMouseUp) : (
                    .otherMouseDown,
                    .otherMouseUp
                )
                func event(_ type: NSEvent.EventType) -> NSEvent? {
                    NSEvent.mouseEvent(
                        with: type,
                        location: point,
                        modifierFlags: left ? flags : [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber,
                        context: nil,
                        eventNumber: 0,
                        clickCount: 1,
                        pressure: type == up ? 0 : 1
                    )
                }
                func catcher(in view: NSView) -> MiddleClick.Catch? {
                    for sub in view.subviews.reversed() {
                        if let found = catcher(in: sub) {
                            return found
                        }
                    }
                    // (An otherMouseDown made here says button 0, so the
                    // middle button's is taken as given.)
                    guard let view = view as? MiddleClick.Catch, !left || MiddleClick.Catch.takes(
                        event(down),
                        command: view.command
                    )
                    else {
                        return nil
                    }
                    return view.convert(view.bounds, to: nil).contains(point) ? view : nil
                }
                let before = browser.tabs.count
                guard let target = catcher(in: frame) else {
                    if left {
                        answer(["caught": false, "tabsBefore": before, "tabsAfter": before])
                        return
                    }
                    answer(["error": "nothing catches the middle button there"])
                    return
                }
                if let press = event(down) {
                    left ? target.mouseDown(with: press) : target.otherMouseDown(with: press)
                }
                if let release = event(up) {
                    left ? target.mouseUp(with: release) : target.otherMouseUp(with: release)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    answer(["caught": true, "tabsBefore": before, "tabsAfter": browser.tabs.count])
                }
                return
            }
            if let dx = request["drag"] as? Double {
                // A press there dragged `dx` points to the right and let go,
                // handed to the view under it, as `double` is. Never to a
                // strip: its drag is the system's own window drag, which
                // follows the real pointer (idea 928's probe asks the page's).
                guard Store.testing else {
                    answer(["error": "hit … drag only works on a --test run"])
                    return
                }
                guard let hit, !(hit is DragStrip.Strip) else {
                    answer([
                        "error": "a drag there would move the window",
                        "view": "Strip",
                    ])
                    return
                }
                let before = window.frame
                func event(_ type: NSEvent.EventType, _ at: NSPoint) -> NSEvent? {
                    NSEvent.mouseEvent(
                        with: type,
                        location: at,
                        modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber,
                        context: nil,
                        eventNumber: 0,
                        clickCount: 1,
                        pressure: type == .leftMouseUp ? 0 : 1
                    )
                }
                if let down = event(.leftMouseDown, point) {
                    hit.mouseDown(with: down)
                }
                for step in 1...8 {
                    let at = NSPoint(x: point.x + dx * Double(step) / 8, y: point.y)
                    if let drag = event(.leftMouseDragged, at) {
                        hit.mouseDragged(with: drag)
                    }
                }
                if let up = event(.leftMouseUp, NSPoint(x: point.x + dx, y: point.y)) {
                    hit.mouseUp(with: up)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    answer([
                        "view": String("\(type(of: hit))".prefix(60)),
                        "moved": window.frame.origin != before.origin,
                    ])
                }
                return
            }
            if request["double"] as? Bool == true {
                // A double-click there, handed to the view under it — through
                // the window it would never arrive, the probe being in the
                // back. On a test run only, and meant for a probe started
                // hidden, where the window changing size shows on no screen.
                guard Store.testing else {
                    answer(["error": "hit … double only works on a --test run"])
                    return
                }
                let before = window.frame
                func event(_ type: NSEvent.EventType, _ clicks: Int) -> NSEvent? {
                    NSEvent.mouseEvent(
                        with: type,
                        location: point,
                        modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber,
                        context: nil,
                        eventNumber: 0,
                        clickCount: clicks,
                        pressure: type == .leftMouseUp ? 0 : 1
                    )
                }
                if let strip = hit as? DragStrip.Strip {
                    strip.performDoubleClick(at: strip.convert(point, from: nil))
                } else {
                    for clicks in [1, 2] {
                        if let down = event(.leftMouseDown, clicks) {
                            hit?.mouseDown(with: down)
                        }
                        if let up = event(.leftMouseUp, clicks) {
                            hit?.mouseUp(with: up)
                        }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    let after = window.frame
                    answer([
                        "view": hit.map { String("\(type(of: $0))".prefix(60)) } ?? "",
                        "before": [Int(before.width), Int(before.height)],
                        "after": [
                            Int(after.width),
                            Int(after.height),
                        ],
                        "zoomed": window.isZoomed,
                    ])
                }
                return
            }
            answer([
                "view": hit.map { String("\(type(of: $0))".prefix(60)) } ?? "",
                "canMoveWindow": hit?.mouseDownCanMoveWindow ?? false,
                "windowMovable": window.isMovable,
                "titleBar": y <= Double(window.frame.height - window.contentLayoutRect.height),
                // Whether the window is movable with the pointer resting
                // there, as window managers find it (idea 744).
                "movableHovered": DragStrip.hover(window, at: point),
                // And whether AppKit would then carry it off on a single
                // press there, by its own rule (idea 935).
                "titleDragHovered": DragStrip.Strip.titleDrag ?? NSNull(),
            ])

        case "field":
            // Text put into the address field the way a paste puts it — the
            // whole of it replacing what is selected — or typed a character
            // at a time, each timed from the moment it goes in to the moment
            // the run loop next rests: the list worked out, SwiftUI's update
            // and Core Animation's commit included. Only on a SEARCH_PROBE run.
            guard Store.testing
            else {
                answer(["error": "field only works on a --test run — it would type into your browser"])
                return
            }
            guard let text = request["text"] as? String, !text.isEmpty else {
                answer(["error": "field needs some text"])
                return
            }
            let pieces = request["type"] as? Bool == true ? text.map(String.init) : [text]
            if browser.fieldShowing {
                browser.askFocus()
            } else {
                browser.edit()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let field = Bench.addressField(in: (browser.window ?? Links.window)?.contentView),
                      let editor = field.currentEditor() as? NSTextView
                else {
                    answer(["error": "the address field has no editor"])
                    return
                }
                var times: [[Double]] = []
                @MainActor func next(_ index: Int) {
                    guard index < pieces.count else {
                        var out: [String: Any] = [
                            "field": field.stringValue,
                            "typed": browser.typed,
                            "offers": browser.offers.map(\.key),
                            "ms": times,
                        ]
                        guard request["go"] as? Bool == true, let tab = browser.active else {
                            answer(out)
                            return
                        }
                        // Then Return, as the field's own delegate takes it:
                        // how long until WebKit is loading the page.
                        out["viewWasBuilt"] = tab.built != nil
                        let start = CACurrentMediaTime()
                        var loading: Double?
                        let watch = tab.nav.$loading.first(where: { $0 })
                            .sink { _ in loading = (CACurrentMediaTime() - start) * 1000 }
                        // When Return went, on the clock a page's
                        // performance.timeOrigin is on (Tests/mem_at_rest.py).
                        out["submittedAt"] = Date().timeIntervalSince1970 * 1000
                        browser.submit()
                        out["returned"] = (CACurrentMediaTime() - start) * 1000
                        Bench.whenResting(since: start) { rested in
                            out["rested"] = rested
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                watch.cancel()
                                out["loading"] = loading ?? -1
                                answer(out)
                            }
                        }
                        return
                    }
                    let start = CACurrentMediaTime()
                    editor.insertText(pieces[index], replacementRange: NSRange(location: NSNotFound, length: 0))
                    let inserted = (CACurrentMediaTime() - start) * 1000
                    Bench.whenResting(since: start) { rested in
                        times.append([inserted, rested])
                        DispatchQueue.main.async { next(index + 1) }
                    }
                }
                next(0)
            }

        case "switcher":
            // The ⌃Tab switcher as it stands: up or not, the pick, and where
            // the panel and each card are in the window (top-left points).
            let sw = browser.tabSwitcher
            // "keys": Settings › Tabs › Keys in the tab switcher, on or off.
            if let on = request["keys"] as? Bool {
                browser.prefs.switcherKeys = on
            }
            // "clickAt": [x, y], a click in the window's top-left points, as
            // the window's own monitor hands it on (Browser.clickTabSwitcher).
            if let at = request["clickAt"] as? [Double], at.count == 2 {
                _ = browser.clickTabSwitcher(at: CGPoint(x: at[0], y: at[1]))
            }
            // A moon (a small window's tab) by its address.
            func short(_ id: Tab.ID?) -> String {
                guard let id else {
                    return ""
                }
                guard let tab = browser.tabs.first(where: { $0.id == id }) else {
                    return LittleWindow.holding(id)?.tab.address?.absoluteString ?? ""
                }
                return Bench.short(tab)
            }
            func box(_ r: CGRect) -> [Double] {
                [r.minX, r.minY, r.width, r.height].map { Double($0) }
            }
            answer([
                "visible": sw.visible,
                "selected": short(sw.selectedID),
                "candidates": sw.candidates.map { short($0) },
                "moons": sw.moons.map { LittleWindow.holding($0)?.tab.address?.absoluteString ?? "" },
                "muted": (browser.tabs + LittleWindow.all.map(\.tab)).filter(\.muted).map { short($0.id) },
                "panel": box(sw.panelFrame),
                "cards": Dictionary(
                    sw.cardFrames.map { (short($0.key), box($0.value)) },
                    uniquingKeysWith: { a, _ in a }
                ),
                "closes": Dictionary(
                    sw.closeFrames.map { (short($0.key), box($0.value)) },
                    uniquingKeysWith: { a, _ in a }
                ),
                "active": short(browser.activeID),
            ])

        case "recording":
            // The recording pill (RecordingIndicator.swift): lines put up as
            // ExtensionCapture would, a page lent to it, what it shows, and a
            // picture of it drawn off every screen. A test run never puts
            // the pill itself on a screen. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "recording only works on a --test run"])
                return
            }
            let pill = RecordingIndicator.shared
            func state(_ extra: [String: Any] = [:]) -> [String: Any] {
                var out: [String: Any] = [
                    "lines": pill.lines.map { [$0.id, $0.name, $0.what] },
                    "shown": pill.shown.map(\.id),
                    "recordingTabs": browser.tabs.filter(\.recording).map { Bench.short($0) },
                    "onScreen": NSApp.windows
                        .contains {
                            $0 is NSPanel && $0.isVisible && $0.contentView?.subviews
                                .contains { $0 is NSHostingView<PillView> } == true
                        },
                ]
                out.merge(extra) { _, new in new }
                return out
            }
            switch request["action"] as? String ?? "state" {
            case "show":
                let names = request["names"] as? [String] ?? ["Loom"]
                let what = request["what"] as? String ?? "is recording your screen"
                let page = find(request, in: browser)?.built
                let site = request["site"] as? Bool ?? false
                pill.update(
                    names.map { RecordingLine(id: $0.lowercased(), name: $0, what: what, dismissible: site) },
                    pages: page.map { [$0] } ?? []
                )
                answer(state())
            case "stop":
                var stopped = ""
                pill.onStop = { stopped = $0 }
                pill.stop(request["name"] as? String ?? "")
                answer(state(["stopped": stopped]))
            case "dismiss":
                pill.dismiss(request["name"] as? String ?? "")
                answer(state())
            case "clear":
                pill.update([])
                answer(state())
            case "host", "release":
                guard let tab = find(request, in: browser), let web = tab.built else {
                    answer(missing(request))
                    return
                }
                // Where the page was before it was lent, to check it comes back there.
                if request["action"] as? String == "host" {
                    Bench.lentFrom[ObjectIdentifier(web)] = web.superview.map { WeakView($0) } ?? WeakView(nil)
                    pill.host(web)
                } else {
                    pill.release(web)
                }
                let home = Bench.lentFrom[ObjectIdentifier(web)]?.view
                answer(state(["hosted": pill.hosts(web), "backHome": web.superview === home]))
            case "picture":
                guard let path = request["path"] as? String,
                      let rep = pill.picture(dark: request["dark"] as? Bool == true),
                      let data = rep.representation(using: .png, properties: [:])
                else {
                    answer(["error": "no picture"])
                    return
                }
                try? data.write(to: URL(fileURLWithPath: path))
                answer(state(["saved": path]))
            default:
                answer(state())
            }

        case "suggest":
            // The engine's suggestions under the field (EngineSuggest.swift):
            // the rows, how many questions went out, were let go of or were
            // too slow, and a row taken as a click takes it. Only on a
            // SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "suggest only works on a --test run"])
                return
            }
            func kind(_ offer: Suggestion) -> String {
                switch offer.kind {
                case .suggested:
                    "suggested"
                case .searched:
                    "searched"
                case .search:
                    "search"
                case .open:
                    "open"
                case .visited:
                    "visited"
                case .bookmark:
                    "bookmark"
                case .known:
                    "known"
                case .elsewhere:
                    "elsewhere"
                case .command:
                    "command"
                }
            }
            func state(_ extra: [String: Any] = [:]) -> [String: Any] {
                var out: [String: Any] = [
                    "typed": browser.typed,
                    "editing": browser.editing,
                    "offers": browser.offers.map { [$0.key, kind($0), $0.url.absoluteString] },
                    // The grey rest of an address the field would finish to.
                    "ending": browser.ending ?? "",
                    // ⌘K's line when it has no page to offer.
                    "note": browser.switcherNote ?? "",
                    "asked": browser.suggester.asked,
                    "cancelled": browser.suggester.cancelled,
                    "tooSlow": browser.suggester.tooSlow,
                    "on": browser.prefs.engineSuggests,
                    "shy": browser.active?.shy ?? false,
                    "address": browser.active?.address?.absoluteString ?? "",
                    "pending": browser.active?.pending?.absoluteString ?? "",
                    // The row Return takes, or -1 for what was typed.
                    "picked": browser.picked ?? -1,
                    // What the field shows: what was typed and its grey ending,
                    // or the row walked to.
                    "completed": browser.completed,
                ]
                out.merge(extra) { _, new in new }
                return out
            }
            if let on = request["on"] as? Bool {
                browser.prefs.engineSuggests = on
            }
            switch request["action"] as? String ?? "state" {
            case "edit":
                browser.edit(floating: request["floating"] as? Bool ?? false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let field = Bench.addressField(in: browser.window?.contentView)?.stringValue
                    let copied = field.flatMap { text in
                        browser.copiedFieldAddress(text, selection: NSRange(location: 0, length: text.utf16.count))
                    }
                    answer(state(["field": field as Any? ?? NSNull(), "copied": copied as Any? ?? NSNull()]))
                }
            case "take":
                let index = request["index"] as? Int ?? 0
                guard browser.offers.indices.contains(index) else {
                    answer(state(["error": "no row \(index)"]))
                    return
                }
                browser.take(browser.offers[index])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { answer(state()) }
            case "walk":
                browser.walk(request["step"] as? Int ?? 1)
                answer(state(["picked": browser.picked ?? -1, "completed": browser.completed]))
            case "go":
                browser.submit()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { answer(state()) }
            case "esc":
                browser.dismiss()
                answer(state())
            case "sendable":
                answer(["sendable": EngineSuggest.sendable(request["text"] as? String ?? "")])
            default:
                answer(state())
            }

        case "sitesearch":
            // Search a site from the address field (SiteSearch.swift): what
            // it offers and holds, Tab, ⌫ in an empty field, Esc, Return,
            // and the sites it has learned. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "sitesearch only works on a --test run"])
                return
            }
            func state(_ extra: [String: Any] = [:]) -> [String: Any] {
                var out: [String: Any] = [
                    "offer": browser.siteOffer?.name ?? "",
                    "chip": browser.siteChip?.name ?? "",
                    "typed": browser.typed,
                    "offers": browser.offers.map { [$0.key, $0.url.absoluteString] },
                    "editing": browser.editing,
                    "learned": SiteSearch.learned.map { [$0.name, $0.host, $0.template] },
                    "address": browser.active?.address?.absoluteString ?? "",
                ]
                out.merge(extra) { _, new in new }
                return out
            }
            switch request["action"] as? String ?? "state" {
            case "tab":
                answer(state(["took": browser.lockSiteOffer()]))
            case "delete":
                guard let field = Bench.addressField(in: (browser.window ?? Links.window)?.contentView),
                      let editor = field.currentEditor() as? NSTextView
                else {
                    answer(["error": "no field editor"])
                    return
                }
                editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
                answer(state())
            case "esc":
                browser.dismiss()
                answer(state())
            case "go":
                browser.submit()
                DispatchQueue.main
                    .asyncAfter(deadline: .now() + 0.5) {
                        answer(state(["pending": browser.active?.pending?.absoluteString ?? ""]))
                    }
            case "learn":
                guard let page = (request["page"] as? String).flatMap(URL.init(string:)),
                      let description = (request["description"] as? String).flatMap(URL.init(string:))
                else {
                    answer(["error": "sitesearch learn needs page and description"])
                    return
                }
                SiteSearch.learn(from: page, description: description)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { answer(state()) }
            case "adopt":
                // A learned site kept as learn keeps one, past the fetch: the
                // name a description gives itself is never read.
                SiteSearch.adopt(host: request["host"] as? String ?? "", template: request["template"] as? String ?? "")
                answer(state())
            case "forget":
                SiteSearch.forget()
                answer(state())
            default:
                answer(state())
            }

        case "bookmark":
            // A bookmark picked from the button's list, through the same
            // call the list makes: how long until WebKit is loading it, and
            // until the run loop rests. Only on a SEARCH_PROBE run.
            guard Store.testing
            else {
                answer(["error": "bookmark only works on a --test run — it would load a page in your tab"])
                return
            }
            guard let url = (request["url"] as? String).flatMap(Address.url(from:))
            else {
                answer(["error": "bookmark needs a url"])
                return
            }
            // "new": into a new tab, whose page has yet to be built.
            if request["new"] as? Bool == true {
                browser.newTab()
            }
            guard let tab = browser.active else {
                answer(["error": "no tab to open it in"])
                return
            }
            browser.bookmarksOpen = true
            let built = tab.built != nil
            var loading: Double?
            let start = CACurrentMediaTime()
            let watch = tab.nav.$loading.first(where: { $0 })
                .sink { _ in loading = (CACurrentMediaTime() - start) * 1000 }
            browser.pickBookmark(url)
            let returned = (CACurrentMediaTime() - start) * 1000
            Bench.whenResting(since: start) { rested in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    watch.cancel()
                    answer([
                        "returned": returned,
                        "loading": loading ?? -1,
                        "rested": rested,
                        "viewWasBuilt": built,
                        "listStillOpen": browser.bookmarksOpen,
                        "sameTab": browser.active?.id == tab.id,
                    ])
                }
            }

        case "dropdown":
            // The bookmark button's list, laid out off every screen, never in
            // a popover: its height as it opens, the list's part of it, and
            // how tall the tree is with every folder open.
            // "popover": the list in the controller a popover is given, off
            // every screen, and the size it asks its popover for (a SwiftUI
            // popover follows its controller's preferred size); with a
            // folder's name, that folder opened or closed in it first, as a
            // click on its row does; "close" lets it go. A hidden probe's
            // window never puts a real popover up. Only on a SEARCH_PROBE run.
            if let what = request["popover"] as? String {
                guard Store.testing else {
                    answer(["error": "dropdown popover only works on a --test run"])
                    return
                }
                switch what {
                case "open":
                    // How long the list took to be made and laid out, and how
                    // many of its rows were built for it (idea 879).
                    Bench.bodies["bookmarkRow"] = 0
                    let start = CACurrentMediaTime()
                    let held = NSHostingController(rootView: BookmarksDropdown(
                        browser: browser,
                        bookmarks: browser.bookmarks
                    ))
                    held.sizingOptions = [.preferredContentSize]
                    _ = held.view
                    held.view.layoutSubtreeIfNeeded()
                    held.view.frame.size = held.preferredContentSize
                    held.view.layoutSubtreeIfNeeded()
                    held.view.displayIfNeeded()
                    Bench.dropdownMade = ((CACurrentMediaTime() - start) * 1000, Bench.bodies["bookmarkRow"] ?? 0)
                    Bench.dropdownHeld = held
                case "close":
                    Bench.dropdownHeld = nil
                default:
                    if let folder = Bookmarks.folders(browser.bookmarks.roots).first(where: { $0.node.title == what }) {
                        BookmarksDropdown.benchToggle.send(folder.node.id)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    Bench.dropdownHeld?.view.layoutSubtreeIfNeeded()
                    answer([
                        "popover": Double(Bench.dropdownHeld?.preferredContentSize.height ?? 0),
                        "madeMs": Bench.dropdownMade.ms,
                        "rowsBuilt": Bench.dropdownMade.rows,
                    ])
                }
                return
            }
            let dropdown = BookmarksDropdown(browser: browser, bookmarks: browser.bookmarks)
            let whole = NSHostingView(rootView: dropdown).fittingSize
            let all = Set(Bookmarks.folders(browser.bookmarks.roots).map(\.node.id))
            let outline = BookmarkOutline(
                bookmarks: browser.bookmarks,
                expanded: .constant(all),
                open: { _ in },
                openInNewTab: { _ in }
            )
            .padding(6)
            .frame(width: 280)
            // As it opens, folders closed: what the list was once sized by.
            let closed = BookmarkOutline(
                bookmarks: browser.bookmarks,
                expanded: .constant([]),
                open: { _ in },
                openInNewTab: { _ in }
            )
            .padding(6)
            .frame(width: 280)
            // And as it opens now, with what opens with it.
            let opening = BookmarksDropdown.opening(browser.bookmarks.roots)
            let shown = BookmarkOutline(
                bookmarks: browser.bookmarks,
                expanded: .constant(opening),
                open: { _ in },
                openInNewTab: { _ in }
            )
            .padding(6)
            .frame(width: 280)
            answer([
                "height": Double(whole.height),
                "width": Double(whole.width),
                "list": Double(dropdown.listHeight),
                "listAllOpen": Double(BookmarksDropdown.listHeight(browser.bookmarks.roots, open: nil)),
                "allOpen": Double(NSHostingView(rootView: outline).fittingSize.height),
                "closed": Double(NSHostingView(rootView: closed).fittingSize.height),
                "shown": Double(NSHostingView(rootView: shown).fittingSize.height),
                "opening": opening.count,
            ])

        case "bar":
            // The bookmarks bar as laid out in this window, off every screen:
            // its top level, which of them its » holds, and that menu, every
            // folder in it opened. "width": the window that wide first (a
            // hidden probe's, on no screen). "pick": the »'s item of that
            // title chosen, as a click on it would. "iconsOnly": Settings'
            // Show icons only switched first; the answer has each one's
            // tooltip ("tips"). "path": a PNG of the bar as drawn there.
            guard Store.testing else {
                answer(["error": "bar only works on a --test run — it would size your window"])
                return
            }
            guard let window = browser.window else {
                answer(["error": "no window"])
                return
            }
            if let on = request["iconsOnly"] as? Bool {
                browser.prefs.bookmarksIconsOnly = on
            }
            if let on = request["newTabOnly"] as? Bool {
                browser.prefs.bookmarksNewTabOnly = on
            }
            if let width = request["width"] as? Double {
                var frame = window.frame
                frame.size.width = width
                window.setFrame(frame, display: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                window.contentView?.layoutSubtreeIfNeeded()
                let hiddenIDs = Bench.barHidden[ObjectIdentifier(browser)] ?? []
                let roots = browser.bookmarks.roots
                let hidden = roots.filter { hiddenIDs.contains($0.id) }
                let menu = BookmarkMenu.shared.overflow(hidden, title: "More Bookmarks")
                func lines(_ items: [NSMenuItem], _ depth: Int) -> [[String: Any]] {
                    items.flatMap { item -> [[String: Any]] in
                        var out: [[String: Any]] = [[
                            "depth": depth,
                            "title": item.title,
                            "folder": item.submenu != nil,
                        ]]
                        if let sub = item.submenu {
                            BookmarkMenu.shared.menuNeedsUpdate(sub)
                            // A folder's Open All at its foot left out, as `marks` does.
                            out += lines(sub.items.filter { !$0.isSeparatorItem && $0.tag != 0x5EAD }, depth + 1)
                        }
                        return out
                    }
                }
                let before = browser.tabs.count
                if let pick = request["pick"] as? String,
                   let index = menu.items.firstIndex(where: { $0.title == pick }) {
                    menu.performActionForItem(at: index)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let frames = roots.map { node -> [Double] in
                        let f = Bench.barFrames[node.id] ?? .zero
                        return [Double(f.minX), Double(f.minY), Double(f.width), Double(f.height)]
                    }
                    let iconsOnly = browser.prefs.bookmarksIconsOnly
                    var saved = ""
                    if let path = request["path"] as? String, let view = window.contentView {
                        let laid = roots.compactMap { Bench.barFrames[$0.id] }.filter { $0.height > 0 }
                        let top = (laid.map(\.minY).min() ?? 0) - 4
                        let strip = NSRect(
                            x: 0,
                            y: view.isFlipped ? top : view.bounds.height - top - BookmarksBar.height,
                            width: view.bounds.width,
                            height: BookmarksBar.height
                        )
                        if let picture = view.bitmapImageRepForCachingDisplay(in: strip) {
                            view.cacheDisplay(in: strip, to: picture)
                            if (try? picture.representation(using: .png, properties: [:])?
                                .write(to: URL(fileURLWithPath: path))) != nil {
                                saved = path
                            }
                        }
                    }
                    answer([
                        "width": Double(window.frame.width),
                        "roots": roots.map(\.label),
                        "frames": frames,
                        "iconsOnly": iconsOnly,
                        "saved": saved,
                        "tips": roots.map { BookmarksBar.Item.tip($0, iconsOnly: iconsOnly) },
                        "bare": roots.map { BookmarksBar.Item.bare($0, iconsOnly: iconsOnly) },
                        "hidden": hidden.map(\.label),
                        "menu": lines(menu.items, 0),
                        "tabsBefore": before,
                        "tabsAfter": browser.tabs.count,
                        "active": browser.active?.address?.absoluteString ?? "",
                        // How far down the window the page on screen starts:
                        // the bar's height more while the bar is up.
                        "pageTop": browser.active?.built.flatMap { web -> Double? in
                            guard web.window === window, let content = window.contentView else {
                                return nil
                            }
                            let r = web.convert(web.bounds, to: nil)
                            return Double(content.bounds.height - r.maxY)
                        } ?? -1,
                        "barForTab": browser.bookmarksBarForTab,
                    ])
                }
            }

        case "marks":
            // Each bookmark wherever it is shown, nothing drawn on a screen:
            // the bar's buttons laid out off every screen, with their size;
            // each of the bar's folders as the menu it opens, and the menu
            // bar's Bookmarks menu, every folder in them opened; and the
            // button's list, row by row — each with what it reads and
            // whether it wears the site's icon or a letter in its place.
            guard Store.testing else {
                answer(["error": "marks only works on a --test run"])
                return
            }
            // Exercise the row's Rename… sheet. A hidden sheet doesn't get
            // the keyboard, so fill its name field and return its answer.
            if let id = (request["askRename"] as? String).flatMap(UUID.init), let name = request["name"] as? String {
                guard let node = browser.bookmarks.bookmark(id), let window = browser.window, Links.window === window
                else {
                    answer(["error": "no bookmark or window for Rename"])
                    return
                }
                browser.bookmarks.askRename(node)
                guard let sheet = window.attachedSheet, let field = sheet.initialFirstResponder as? NSTextField
                else {
                    answer(["error": "no Rename field"])
                    return
                }
                let initial = field.stringValue
                field.stringValue = name
                window.endSheet(
                    sheet,
                    returnCode: request["cancel"] as? Bool == true ? .alertSecondButtonReturn : .alertFirstButtonReturn
                )
                answer(["initial": initial])
                return
            }
            // "rename": [url, name] — typed into the ⇧⌘B card's Name field.
            if let pair = request["rename"] as? [String],
               pair.count == 2,
               let url = URL(string: pair[0]),
               let kept = browser.bookmarks.bookmark(for: url) {
                BookmarkCard.rename(kept.id, pair[1], in: browser.bookmarks)
            }
            func line(_ depth: Int, _ item: NSMenuItem) -> [String: Any] {
                ["depth": depth, "title": item.title, "folder": item.submenu != nil, "image": item.drawsImage]
            }
            let bar = browser.bookmarks.roots.map { node -> [String: Any] in
                let size = NSHostingView(rootView: BookmarksBar.Item(node: node, act: {})).fittingSize
                return [
                    "label": node.label,
                    "title": node.title,
                    "unnamed": node.unnamed,
                    "width": Double(size.width),
                    "height": Double(size.height),
                ]
            }
            let folders = browser.bookmarks.roots.filter(\.isFolder).map { folder -> [String: Any] in
                ["folder": folder.title, "items": BookmarkMenu.shared.walk(folder).map { line($0.depth, $0.item) }]
            }
            var menu: [[String: Any]] = []
            if let bar = NSApp.mainMenu, let main = bar.items.first(where: { $0.title == "Bookmarks" })?.submenu {
                // The bookmarks go in only while the menu bar is in use
                // (#1137): told it is, as a click on it would, and let go
                // of after.
                NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: bar)
                defer { NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: bar) }
                main.delegate?.menuNeedsUpdate?(main)
                func down(_ items: [NSMenuItem], _ depth: Int) {
                    for item in items where item.tag == 0x5EAC && !item.isSeparatorItem {
                        menu.append(line(depth, item))
                        if let sub = item.submenu {
                            sub.delegate?.menuNeedsUpdate?(sub)
                            down(sub.items, depth + 1)
                        }
                    }
                }
                down(main.items, 0)
            }
            func rows(_ nodes: [Bookmark], _ depth: Int) -> [[String: Any]] {
                nodes.flatMap { node -> [[String: Any]] in
                    [[
                        "depth": depth,
                        "label": node.label,
                        "folder": node.isFolder,
                        "icon": !node.isFolder && Favicons.shared.cached(for: node.address) != nil,
                    ]] + rows(
                        node.children ?? [],
                        depth + 1
                    )
                }
            }
            // "path": the button's list drawn there, every folder open, in
            // the light, off every screen.
            if let path = request["path"] as? String {
                let all = Set(Bookmarks.folders(browser.bookmarks.roots).map(\.node.id))
                let host = NSHostingView(
                    rootView: BookmarkOutline(
                        bookmarks: browser.bookmarks,
                        expanded: .constant(all),
                        open: { _ in },
                        openInNewTab: { _ in }
                    )
                    .padding(6)
                    .frame(width: 280)
                    .background(Palette.ground)
                )
                host.appearance = NSAppearance(named: .aqua)
                host.frame = NSRect(origin: .zero, size: host.fittingSize)
                host.layoutSubtreeIfNeeded()
                if let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: picture)
                    try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
            }
            answer(["bar": bar, "folders": folders, "menu": menu, "list": rows(browser.bookmarks.roots, 0)])

        case "import":
            // Another browser's passwords, bookmarks and history, brought in
            // through the same calls the Welcome and the panels make. Only on
            // a SEARCH_PROBE run, which reads made-up profiles from its own
            // folder's Import/ (see Chromium.base), never a real browser.
            guard Store.testing else {
                answer(["error": "import only works on a --test run"])
                return
            }
            let found = ImportSource.installed()
            guard let source = found.first(where: { $0.name == request["from"] as? String }) else {
                answer(["found": found.map(\.name)])
                return
            }
            // The profile used most recently unless another is named, by its
            // folder or the name the browser gives it; "all" for every one.
            let profile: String?
            switch request["profile"] as? String {
            case nil:
                profile = source.usual
            case "all":
                profile = nil
            case let name?:
                guard let match = source.profiles.first(where: { $0.id == name || $0.name == name }) else {
                    answer(["error": "no profile “\(name)” in \(source.name)", "profiles": source.profiles.map(\.id)])
                    return
                }
                profile = match.id
            }
            let what = request["what"] as? [String] ?? []
            var out: [String: Any] = [
                "found": found.map(\.name),
                "profiles": source.profiles.map(\.id),
                "profile": profile ?? "all",
            ]
            if what.contains("bookmarks") {
                let (added, already, kept) = browser.takeBookmarks(
                    from: source,
                    profile: profile,
                    replacing: request["replace"] as? Bool == true
                )
                out["bookmarks"] = [
                    "added": added,
                    "already": already,
                    "kept": kept,
                    "total": browser.bookmarks.count,
                    "top": browser.bookmarks.roots.map(\.title),
                ]
            }
            if what.contains("history") {
                let places = source.places(profile: profile)
                for place in places {
                    browser.history.take(
                        place.url,
                        title: place.title,
                        count: place.count,
                        last: place.last
                    )
                }
                browser.history.settle()
                out["places"] = places.count
                ImportRecords.note(source.name, places: places.count)
            }
            if what.contains("passwords") {
                let outcome = Result { try source.read(profile: profile) }
                switch outcome {
                case .success(let read):
                    out["read"] = read.logins.count
                    out["skipped"] = read.skipped
                    out["undecrypted"] = read.undecrypted
                case .failure(let error):
                    out["error"] = "\(error)"
                }
                browser.took(outcome, from: source.name)
                out["saved"] = browser.saved.count
            }
            if what.contains("spaces") {
                if let sidebar = source.arcSidebar(profile: profile) {
                    let (spaces, pins, tabs) = browser.takeArc(sidebar, from: source, profile: profile)
                    ImportRecords.note(source.name, spaces: spaces, pinned: pins + tabs)
                    out["arc"] = [
                        "spaces": spaces,
                        "pins": pins,
                        "tabs": tabs,
                        "names": browser.spaces.map(\.name),
                        "usesSpaces": browser.prefs.usesSpaces,
                        "colours": browser.spaces.map(\.colour),
                        "icons": browser.spaces.map(\.symbol),
                        "gradients": browser.spaces.map { $0.gradient?.colours ?? [] },
                    ]
                } else {
                    out["arc"] = "no Arc sidebar"
                }
            }
            if what.contains("tabs") {
                // Its open tabs and groups, read as the sheet counts them,
                // then brought in as Bring them in does.
                let session = source.preview(profile: profile).session
                let got = browser.takeSession(session, from: source, profile: profile)
                out["tabs"] = [
                    "found": session.found,
                    "read": session.tabs,
                    "groups": session.groups.count,
                    "added": got.tabs,
                    "pins": got.pins,
                    "newGroups": got.groups,
                    "groupNames": browser.tabGroups.map(\.name),
                ]
            }
            // What is now recorded from it, as the sheet shows it.
            if let record = ImportRecords.of(source.name) {
                out["record"] = [
                    "bookmarks": record.bookmarks,
                    "places": record.places,
                    "passwords": record.passwords,
                    "ids": record.bookmarkIDs.count,
                ]
            }
            answer(out)

        case "import-preview":
            // What the sheet counts as it opens, for every browser found:
            // its profiles, the one used most recently, and what that one
            // and all of them hold — through the same call the sheet makes,
            // which never asks for a key. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "import-preview only works on a --test run"])
                return
            }
            let asked = Chromium.keyAsks
            func counts(_ preview: ImportSource.Preview) -> [String: Any] {
                [
                    "bookmarks": preview.bookmarks,
                    "places": preview.places,
                    "passwords": preview.passwords,
                    "extensions": preview.extensions,
                ]
            }
            let found = ImportSource.installed().map { source -> [String: Any] in
                let usual = source.usual
                return [
                    "name": source.name,
                    "can": source.canBring,
                    "profiles": source.profiles.map { ["id": $0.id, "name": $0.name] },
                    "default": usual ?? "",
                    "counts": counts(source.preview(profile: usual)),
                    "all": counts(source.preview(profile: nil)),
                ]
            }
            // keyAsked: by this count; keyAskedEver: by anything since launch,
            // the sheet opening included.
            answer([
                "browsers": found,
                "safari": ImportSource.safari,
                "keyAsked": Chromium.keyAsks - asked,
                "keyAskedEver": Chromium.keyAsks,
            ])

        case "import-file":
            // A file another browser exported, through the same call the
            // File… buttons make after their chooser. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "import-file only works on a --test run"])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "import-file needs a path"])
                return
            }
            Task { @MainActor in
                let took = await browser.takeFile(URL(fileURLWithPath: path))
                answer([
                    "said": took.said,
                    "bookmarks": took.bookmarks,
                    "already": took.already,
                    "places": took.places,
                    "kept": took.kept,
                    "skipped": took.skipped,
                    "cancelled": took.cancelled,
                    "total": browser.bookmarks.count,
                    "top": browser.bookmarks.roots.map(\.title),
                    "saved": browser.saved.count,
                ])
            }

        case "export-spaces":
            // File › Export Spaces… without its panel: the file is .json or
            // a bookmarks page by its name. With no path, only the spaces as
            // they would be written. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "export-spaces only works on a --test run"])
                return
            }
            var out: [String: Any] = [:]
            if let path = request["path"] as? String {
                out["said"] = browser.exportSpaces(to: URL(fileURLWithPath: path))
            }
            out["spaces"] = (try? JSONSerialization.jsonObject(with: SpacesExport.json(SpacesExport.gather()))) ?? [:]
            answer(out)

        case "import-spaces-file":
            // Bring Things Over › File… given a Search spaces file.
            guard Store.testing else {
                answer(["error": "import-spaces-file only works on a --test run"])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "import-spaces-file needs a path"])
                return
            }
            answer([
                "said": browser.takeSpacesFile(URL(fileURLWithPath: path)) ?? "not a spaces file",
                "names": browser.spaces.map(\.name),
                "usesSpaces": browser.prefs.usesSpaces,
            ])

        case "remove-folder":
            // The bookmarks list's Remove on a top-level folder, question and
            // all: the real sheet, which `press` with "sheet" answers. Only on
            // a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "remove-folder only works on a --test run"])
                return
            }
            guard let title = request["title"] as? String,
                  let folder = browser.bookmarks.roots.first(where: { $0.isFolder && $0.title == title })
            else {
                answer(["error": "no top-level folder by that title"])
                return
            }
            browser.bookmarks.askRemove(folder)
            answer(["asked": title])
        case "passwords":
            // The passwords panel's list, narrowed as its search box would
            // narrow it, and with "remove" its Remove All… / Remove N…, which
            // `ui confirm` answers. Only on a SEARCH_PROBE run: it takes
            // passwords out of the keychain (the test world's own, by label).
            guard Store.testing else {
                answer(["error": "passwords only works on a --test run"])
                return
            }
            if let filter = request["filter"] as? String {
                browser.hunting = filter
            }
            // "shown": the list as the page holds it now, not read again,
            // so a route to the page that never read it shows as empty.
            if request["shown"] as? Bool != true {
                browser.relist()
            }
            if request["remove"] as? Bool == true {
                browser.forgetShown()
            }
            // Answered once the removals, off the main thread, are done.
            func settled() {
                guard !browser.forgetting else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { settled() }
                    return
                }
                answer([
                    "count": browser.saved.count,
                    "shown": browser.shownSites.reduce(0) { $0 + $1.logins.count },
                    "announced": browser.announcement ?? "",
                ])
            }
            settled()

        case "history":
            // History on a --test run: "take" puts an address in as an import
            // would, since a bench tab's visits never enter it; "forget" drops
            // one as the panel's cross does; "clear" is Clear… with "all" or a
            // space's id chosen, and "scopes" what it offers to choose from.
            // Answers with every address kept.
            guard Store.testing else {
                answer(["error": "history only works on a --test run"])
                return
            }
            if let clear = request["clear"] as? String {
                guard clear == "all" || UUID(uuidString: clear) != nil
                else {
                    answer(["error": "clear takes all or a space's id"])
                    return
                }
                browser.clearHistory(in: UUID(uuidString: clear))
            }
            if request["scopes"] as? Bool == true {
                answer(["scopes": browser.historyScopes.map { ["space": $0.space.uuidString, "name": $0.name] }])
                return
            }
            if let text = request["take"] as? String, let url = Address.url(from: text) {
                browser.history.take(url, title: text, count: request["count"] as? Int ?? 1, last: Date())
                browser.history.settle()
            }
            if let text = request["forget"] as? String, let url = Address.url(from: text) {
                browser.history.forget(History.identity(for: url))
            }
            answer(["history": browser.history.everything().map(\.url.absoluteString)])

        case "import-file-start":
            guard Store.testing else {
                answer(["error": "import-file only works on a --test run"])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "import-file needs a path"])
                return
            }
            guard browser.fileImport == nil else {
                answer(["error": "import already running"])
                return
            }
            Task { @MainActor in
                _ = await browser.takeFile(URL(fileURLWithPath: path))
            }
            answer(["started": true])

        case "import-file-status":
            guard Store.testing else {
                answer(["error": "import-file only works on a --test run"])
                return
            }
            if let job = browser.fileImport {
                answer([
                    "running": true,
                    "filename": job.filename,
                    "message": job.message,
                    "completed": job.completed,
                    "total": job.total ?? -1,
                    "cancelling": job.cancelling,
                ])
            } else {
                answer(["running": false])
            }

        case "import-file-cancel":
            guard Store.testing else {
                answer(["error": "import-file only works on a --test run"])
                return
            }
            browser.cancelFileImport()
            answer(["cancelling": browser.fileImport?.cancelling ?? false])

        case "caret":
            // The field being typed in (the window's first responder): where
            // the caret and the last character are, in window points, against
            // what of the field is in sight — the field's own visible part,
            // within the clip its editor scrolls in (idea 736). Reads only.
            guard Store.testing else {
                answer(["error": "caret only works on a --test run"])
                return
            }
            guard let window = browser.window ?? Links.window,
                  let editor = window.firstResponder as? NSTextView,
                  let field = editor.delegate as? NSTextField
            else {
                answer(["error": "no field is being typed in"])
                return
            }
            answer(Bench.caret(editor, in: field))

        case "fieldscroll":
            // Two fingers over the middle of the field being typed in: DX
            // sideways, DY up or down, in STEPS moves, each sent to the view
            // under them there as AppKit sends a scroll. Back: the field's
            // geometry after, as "caret" tells it, and the view that was
            // under them. Test runs only.
            guard Store.testing else {
                answer(["error": "fieldscroll only works on a --test run"])
                return
            }
            guard let window = browser.window ?? Links.window,
                  let editor = window.firstResponder as? NSTextView,
                  let field = editor.delegate as? NSTextField,
                  let frame = window.contentView?.superview
            else {
                answer(["error": "no field is being typed in"])
                return
            }
            let dx = request["dx"] as? Double ?? 0, dy = request["dy"] as? Double ?? 0
            let steps = max(1, request["steps"] as? Int ?? 5)
            let box = field.convert(field.bounds, to: nil)
            let under = frame.hitTest(frame.convert(NSPoint(x: box.midX, y: box.midY), from: nil))
            // Began, changed for each move after, and ended with no move.
            for n in 0...steps {
                let x = n < steps ? dx / Double(steps) : 0, y = n < steps ? dy / Double(steps) : 0
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: Int32(y),
                    wheel2: Int32(x),
                    wheel3: 0
                )
                else {
                    continue
                }
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: n == 0 ? 1 : n < steps ? 2 : 4)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: x)
                if let event = NSEvent(cgEvent: cg) {
                    under?.scrollWheel(with: event)
                }
            }
            var out = Bench.caret(editor, in: field)
            out["under"] = under.map { String(describing: type(of: $0)) } ?? ""
            answer(out)

        case "tab-type":
            // The field in the tab, on the tab in front: the edit begun as a
            // click on it does, what is given typed into it key by key as the
            // keyboard would, then "keys" (down, up, return, delete) pressed.
            // What the field and its list are left showing. Test runs only.
            guard Store.testing else {
                answer(["error": "tab-type only works on a --test run"])
                return
            }
            guard let tab = browser.active else {
                answer(["error": "no tab"])
                return
            }
            if browser.editingTab != tab.id {
                browser.beginTabEdit(tab)
            }
            let text = request["text"] as? String ?? ""
            let keys = request["keys"] as? [String] ?? []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let editor = browser.window?.firstResponder as? NSTextView,
                      let field = editor.delegate as? NSTextField
                else {
                    answer(["error": "the field isn't focused"])
                    return
                }
                if request["clear"] as? Bool == true {
                    editor.selectAll(nil)
                    editor.deleteBackward(nil)
                }
                for ch in text {
                    editor.insertText(String(ch), replacementRange: editor.selectedRange())
                }
                for key in keys {
                    switch key {
                    case "down":
                        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
                    case "up":
                        editor.doCommand(by: #selector(NSResponder.moveUp(_:)))
                    case "return":
                        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                    case "delete":
                        editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
                    default:
                        break
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let selected = editor.selectedRange()
                    var shot = ""
                    if let path = request["picture"] as? String, TabOffersPanel.picture(to: path) {
                        shot = path
                    }
                    answer([
                        "field": field.stringValue,
                        "selected": [selected.location, selected.length],
                        "offers": browser.tabOffers.map { "\($0.key) | \($0.url.absoluteString)" },
                        "picked": browser.tabPicked ?? -1,
                        "listShown": TabOffersPanel.isShown,
                        "editing": browser.editingTab != nil,
                        "draft": browser.tabDraft,
                        "active": browser.active?.address?.absoluteString ?? "",
                        "picture": shot,
                    ])
                }
            }

        case "settings":
            // Settings as SettingsIndex has it (Tests/settings_layout.py):
            // every row with its section, group and keys; what Find a
            // setting finds for some words; a merged control moved as its
            // row moves it; the merged values read back. Test runs only.
            guard Store.testing else {
                answer(["error": "settings only works on a --test run"])
                return
            }
            if let id = request["set"] as? String {
                guard let value = request["value"], SettingsIndex.apply(id, value, to: browser.prefs) else {
                    answer(["error": "settings set ID VALUE: unknown id or value"])
                    return
                }
            }
            var reply: [String: Any] = [
                "values": SettingsIndex.values(browser.prefs),
                "settingsPage": browser.settingsPage.rawValue,
            ]
            if let words = request["find"] as? String {
                reply["found"] = SettingsIndex.find(words).map(SettingsIndex.describe)
            } else {
                reply["items"] = SettingsIndex.items.map(SettingsIndex.describe)
                reply["pages"] = SettingsPanel.Page.blocks.flatMap { $0 }.map(\.rawValue)
            }
            answer(reply)

        case "icloud":
            // Sync with iCloud as it stands (Tests/icloud_sync_off.py): on
            // or not, whether this build could, and whether anything is
            // running, waiting or listening. "on": asks the switch to turn
            // on, which a test run always refuses: CloudKit is never
            // reached from one. Test runs only.
            //
            // The default for a new install (SyncDefault.swift): "new", where
            // the welcome's switches start, Handoff, and "leave": true
            // leaves the welcome as Skip or Start browsing does, with its
            // switches as they start unless "sync" or "handoff" say otherwise.
            guard Store.testing else {
                answer(["error": "icloud only works on a --test run"])
                return
            }
            let icloud = ICloudSync.shared
            if request["turn"] as? String == "on" {
                icloud.turnOn()
            }
            let starts = SyncDefault.startsNow()
            if request["leave"] as? Bool == true, browser.welcoming {
                SyncDefault.welcomeLeft(
                    sync: request["sync"] as? Bool ?? starts.sync,
                    handoff: request["handoff"] as? Bool ?? starts.handoff,
                    prefs: browser.prefs,
                    icloud: icloud
                )
                browser.prefs.welcomed = true
                browser.welcoming = false
            }
            // "entitled": the signature carries the container and CloudKit,
            // read from the process alone; nothing asks CloudKit.
            // The open tabs as this Mac's device record would carry them,
            // groups and all (idea 1093), whether or not sync is on.
            let side = MacSide()
            let pages = side.openTabs()
            let record = DeviceTabs(
                name: "probe",
                platform: "macos",
                at: Date(timeIntervalSinceReferenceDate: 0),
                tabs: pages,
                groups: side.openGroups(for: pages)
            )
            let published = ICloudMerge.outgoing(record, over: nil, shape: .device).map {
                String(
                    decoding: $0,
                    as: UTF8.self
                )
            } ?? ""
            answer([
                "published": published,
                "on": icloud.on,
                "available": icloud.available,
                "entitled": ICloudSync.entitled,
                "scheduled": icloud.isScheduled,
                "engine": icloud.engine != nil,
                "joined": icloud.joined,
                "folderSync": Sync.shared.on,
                "stored": Store.settings.object(forKey: ICloudSync.onKey) != nil,
                "file": FileManager.default.fileExists(atPath: Store.file("icloud.json").path),
                "summary": icloud.summary(otherwise: "off"),
                "new": SyncDefault.isNew(Store.settings),
                "welcoming": browser.welcoming,
                "starts": {
                    let now = SyncDefault.startsNow()
                    return ["sync": now.sync, "handoff": now.handoff]
                }(),
                "handoff": browser.prefs.handoff,
                "handoffStored": Store.settings.object(forKey: "handoff") != nil,
                "offered": browser.window?.userActivity != nil,
            ])

        case "icloudpair":
            // Sync with iCloud between two hidden probes (Tests/icloud_two_macs.py),
            // over a shared folder rather than CloudKit (ICloudStandIn.swift):
            // this Mac's real pins, folders and rows, a stand-in iCloud.
            // "start" FOLDER joins, "sync" puts up what changed here, "fetch"
            // takes what the other wrote (ONLY: records whose names start
            // so), "stop". Test runs only.
            guard Store.testing else {
                answer(["error": "icloudpair only works on a --test run"])
                return
            }
            let suite = "com.officecommun.search.icloudpair.\(getpid())"
            func state(_ extra: [String: Any] = [:]) -> [String: Any] {
                var out: [String: Any] = [
                    "joined": Bench.pair?.sync.joined ?? false,
                    "records": (Bench.pair?.sync.ledger.values.keys.sorted() ?? []),
                ]
                // The open tabs as History › Tabs on Your Other Devices lists
                // them (idea 1112): this Mac's record as it stands in the
                // ledger, and each other device's, by section: its group's
                // name (null: in none) and its pages' addresses.
                func sections(_ tabs: DeviceTabs) -> [[String: Any]] {
                    tabs.sections.map {
                        [
                            "group": $0.group?.name ?? NSNull(),
                            "colour": $0.group?.colour ?? NSNull(),
                            "pages": $0.pages.map(\.url),
                        ]
                    }
                }
                if let sync = Bench.pair?.sync {
                    out["mine"] = sync.ledger.values[sync.ledger.deviceKey]
                        .flatMap { ICloudMerge.decode(DeviceTabs.self, $0) }.map(sections) ?? []
                    out["others"] = sync.devices
                        .map { ["name": ICloudSync.title($0.tabs), "sections": sections($0.tabs)] }
                }
                for (key, value) in extra {
                    out[key] = value
                }
                return out
            }
            switch request["action"] as? String ?? "state" {
            case "start":
                guard Bench.pair == nil,
                      let path = request["folder"] as? String,
                      !path.isEmpty
                else {
                    answer(["error": "start needs FOLDER, once"])
                    return
                }
                guard let defaults = UserDefaults(suiteName: suite) else {
                    answer(["error": "no defaults"])
                    return
                }
                defaults.removePersistentDomain(forName: suite)
                let engine = ICloudFolderEngine(folder: URL(fileURLWithPath: path, isDirectory: true))
                let sync = ICloudSync(local: MacSide(), defaults: defaults, file: nil, available: true) { owner, _ in
                    engine.owner = owner
                    return engine
                }
                engine.owner = sync
                Bench.pair = (sync, engine)
                sync.turnOn()
                Task { @MainActor in
                    await sync.join()
                    answer(state(["sent": engine.flush()]))
                }
            case "sync":
                guard let pair = Bench.pair else {
                    answer(["error": "not started"])
                    return
                }
                pair.sync.publish()
                answer(state(["sent": pair.engine.flush()]))
            case "fetch":
                guard let pair = Bench.pair else {
                    answer(["error": "not started"])
                    return
                }
                pair.engine.only = request["only"] as? String
                Task { @MainActor in
                    try? await pair.engine.fetch()
                    answer(state())
                }
            case "stop":
                Bench.pair?.sync.turnOff()
                Bench.pair = nil
                UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
                answer(state())
            default:
                answer(state())
            }

        case "menus":
            // Every menu of the menu bar, by title, after SwiftUI has filled
            // it — and whether the AI add-on counts as on. Reads only.
            guard Store.testing else {
                answer(["error": "menus only works on a --test run"])
                return
            }
            var menus: [String: [String]] = [:]
            // Items that put a window in full screen, wherever they are,
            // with their keys and action (#1176). Read, never pressed.
            var fullScreen: [[String: Any]] = []
            for item in NSApp.mainMenu?.items ?? [] {
                guard let menu = item.submenu else {
                    continue
                }
                menu.delegate?.menuNeedsUpdate?(menu)
                menus[item.title] = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title)
                for entry in menu.items where entry.action == #selector(NSWindow.toggleFullScreen(_:))
                    ||
                    (entry.keyEquivalent == "f" && entry.keyEquivalentModifierMask
                        .intersection(.deviceIndependentFlagsMask) == [
                            .control,
                            .command,
                        ]) {
                    fullScreen.append([
                        "menu": item.title,
                        "title": entry.title,
                        "key": entry.keyEquivalent,
                        "control": entry.keyEquivalentModifierMask.contains(.control),
                        "command": entry.keyEquivalentModifierMask.contains(.command),
                        "action": entry.action.map(NSStringFromSelector) ?? "",
                        "hidden": entry.isHidden,
                        "enabled": entry.isEnabled,
                    ])
                }
            }
            answer([
                "menus": menus,
                "fullScreenItems": fullScreen,
                "ai": browser.prefs.ai,
                "shipped": AI.shipped,
                "settingsPages": SettingsPanel.Page.allCases.filter { $0 != .ai || AI.shipped }.map(\.rawValue),
                "settingsPage": browser.settingsPage.rawValue,
            ])

        case "textcheck":
            // Text replacement, smart quotes and smart dashes: what the Mac
            // says, what the page's view says, and Edit › Substitutions as it
            // would open, with its ticks. toggle NAME: the menu's own action,
            // which writes WebKit's default in the app's standard domain —
            // the real Search's, for a probe of the real app — so only in a
            // copy under a bundle id of its own (Tests/text_replacement.py).
            guard Store.testing else {
                answer(["error": "textcheck only works on a --test run"])
                return
            }
            let web = find(request, in: browser)?.built ?? browser.active?.built
            if let name = request["toggle"] as? String {
                guard Store.ownContainer else {
                    answer(
                        [
                            "error": "textcheck toggle only works in a copy under its own bundle id — it would switch the real Search's setting",
                        ]
                    )
                    return
                }
                if name == "autocorrect" {
                    // Edit › Spelling and Grammar › Correct Spelling
                    // Automatically, as its Toggle sets it.
                    browser.prefs.autocorrect.toggle()
                } else if name == "predictions" {
                    // Edit › Spelling and Grammar › Show Inline Predictions.
                    browser.prefs.inlinePredictions.toggle()
                } else {
                    guard let kind = Substitution(rawValue: name) else {
                        answer(["error": "toggle quotes|dashes|replacement|autocorrect|predictions"])
                        return
                    }
                    browser.toggleSubstitution(kind, in: web)
                }
            }
            // The menu bar is drawn again a moment after the browser changes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                var mac: [String: Bool] = [:], page: [String: Bool] = [:], kept: [String: Any] = [:]
                let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
                for kind in Substitution.allCases {
                    mac[kind.rawValue] = kind.mac
                    page[kind.rawValue] = kind.isOn(in: web)
                    kept[kind.rawValue] = domain[kind.key] ?? NSNull()
                }
                var items: [[String: Any]] = []
                if let edit = NSApp.mainMenu?.items.first(where: { $0.title == "Edit" })?.submenu {
                    edit.delegate?.menuNeedsUpdate?(edit)
                    if let sub = edit.items.first(where: { $0.title == "Substitutions" })?.submenu {
                        sub.delegate?.menuNeedsUpdate?(sub)
                        items = sub.items.filter { !$0.isSeparatorItem && !$0.isHidden }
                            .map { ["title": $0.title, "on": $0.state == .on] }
                    }
                }
                // Autocorrect: WebKit's own answer, as it ticks a menu item —
                // only given while a field has the caret — the default it
                // keeps, the setting, and the Spelling and Grammar tick.
                let correct = NSMenuItem(
                    title: "",
                    action: NSSelectorFromString("toggleAutomaticSpellingCorrection:"),
                    keyEquivalent: ""
                )
                let field = web.map { $0.validateUserInterfaceItem(correct) } ?? false
                var tick: Any = NSNull()
                if let edit = NSApp.mainMenu?.items.first(where: { $0.title == "Edit" })?.submenu,
                   let spelling = edit.items.first(where: { $0.title == "Spelling and Grammar" })?.submenu {
                    spelling.delegate?.menuNeedsUpdate?(spelling)
                    if let item = spelling.items.first(where: { $0.title == "Correct Spelling Automatically" }) {
                        tick = item.state == .on
                    }
                }
                let autocorrect: [String: Any] = [
                    "page": field ? correct.state == .on : NSNull(),
                    "kept": domain[Preferences.autocorrectKey] ?? NSNull(),
                    "setting": browser.prefs.autocorrect,
                    "menu": tick,
                ]
                // Inline predictions: whether the page's view would show one
                // at the caret now (WebKit asks AppKit), the default kept,
                // the setting, the menu's tick.
                var shows: Any = NSNull()
                let allows = NSSelectorFromString("_allowsInlinePredictions")
                if let web, web.responds(to: allows) {
                    typealias Ask = @convention(c) (AnyObject, Selector) -> Bool
                    shows = unsafeBitCast(web.method(for: allows), to: Ask.self)(web, allows)
                }
                var predictsTick: Any = NSNull()
                if let edit = NSApp.mainMenu?.items.first(where: { $0.title == "Edit" })?.submenu,
                   let item = edit.items.first(where: { $0.title == "Spelling and Grammar" })?.submenu?
                       .items.first(where: { $0.title == "Show Inline Predictions" }) {
                    predictsTick = item.state == .on
                }
                let predictions: [String: Any] = [
                    "page": shows,
                    "kept": domain[Preferences.inlinePredictionsKey] ?? NSNull(),
                    "setting": browser.prefs.inlinePredictions,
                    "menu": predictsTick,
                ]
                answer([
                    "mac": mac,
                    "page": page,
                    "kept": kept,
                    "menu": items,
                    "web": web != nil,
                    "autocorrect": autocorrect,
                    "predictions": predictions,
                ])
            }

        case "menu":
            // The Bookmarks menu as it is about to open: the menu bar
            // told it is being tracked, SwiftUI's own update run on it, its
            // first folder opened — then what each holds. Only on a
            // SEARCH_PROBE run; nothing is drawn.
            guard Store.testing else {
                answer(["error": "menu only works on a --test run"])
                return
            }
            guard let main = NSApp.mainMenu, let menu = main.items.first(where: { $0.title == "Bookmarks" })?.submenu
            else {
                answer(["error": "no Bookmarks menu"])
                return
            }
            // "peek": only what is in it now, nothing opened or filled — to
            // see what an update while it is open left of the bookmarks.
            // "shown"/"hidden": the menu told it opened or closed, as tracking would.
            if request["shown"] as? Bool == true {
                NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: main)
                menu.delegate?.menuWillOpen?(menu)
            }
            if request["swiftui"] as? Bool == true {
                BookmarkMenu.shared.swiftUIUpdate()
            }
            if request["hidden"] as? Bool == true {
                menu.delegate?.menuDidClose?(menu)
                NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: main)
            }
            if request["peek"] as? Bool == true {
                answer(["ours": BookmarkMenu.shared.count, "items": menu.items.count])
                return
            }
            let before = menu.items.count
            let wrapped = menu.delegate.map { "\(type(of: $0))" } ?? "none"
            let start = CACurrentMediaTime()
            NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: main)
            let filled = (CACurrentMediaTime() - start) * 1000
            menu.delegate?.menuNeedsUpdate?(menu)
            let folder = menu.items.first { $0.submenu != nil && $0.tag != 0 }?.submenu
            if let folder {
                folder.delegate?.menuNeedsUpdate?(folder)
            }
            // "open": the first bookmark in that folder picked, as a click would.
            if request["open"] as? Bool == true,
               let folder,
               let index = folder.items.firstIndex(where: { $0.representedObject is URL }) {
                folder.performActionForItem(at: index)
            }
            answer([
                "delegate": wrapped,
                "before": before,
                "after": menu.items.count,
                "ours": BookmarkMenu.shared.count,
                "fillMs": filled,
                "titles": menu.items.prefix(8).map { $0.isSeparatorItem ? "—" : $0.title },
                "firstFolder": folder?.items.prefix(4).map(\.title) ?? [],
                "firstFolderImages": folder?.items.prefix(4).map { $0.image != nil } ?? [],
                "active": browser.active?.address?.absoluteString ?? "",
            ])

        case "keyeq":
            // A ⌘ shortcut pressed while the page has the keyboard, put
            // through the app's key handling and then to the page's view, as
            // AppKit does with a key window — which a hidden probe hasn't.
            // Reports what Search did and what the page saw. Only on a
            // SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "keyeq only works on a --test run"])
                return
            }
            guard let tab = browser.active,
                  let web = tab.built,
                  let window = web.window,
                  let chars = request["chars"] as? String,
                  let code = request["code"] as? Int
            else {
                answer(["error": "keyeq needs a loaded tab, the characters and the key code"])
                return
            }
            var flags: NSEvent.ModifierFlags = [.command]
            if (request["mods"] as? [String] ?? []).contains("shift") {
                flags.insert(.shift)
            }
            window.makeFirstResponder(web)
            guard let event = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                characters: chars,
                charactersIgnoringModifiers: chars,
                isARepeat: false,
                keyCode: UInt16(code)
            ) else {
                answer(["error": "no event"])
                return
            }
            let before = (finding: browser.finding, summoning: browser.editing, folded: browser.folded)
            var firstPass = "search"
            if ContentView.keyHooks[ObjectIdentifier(browser)]?(event) != nil {
                firstPass = "page"
                _ = web.performKeyEquivalent(with: event)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                web.evaluateJavaScript("JSON.stringify(window.__keys || [])") { seen, _ in
                    MainActor.assumeIsolated {
                        answer([
                            "firstPass": firstPass,
                            "pageSaw": seen as? String ?? "",
                            "finding": [before.finding, browser.finding],
                            "fieldUp": [
                                before.summoning,
                                browser.editing,
                            ],
                            "folded": [before.folded, browser.folded],
                        ])
                    }
                }
            }

        case "image-data":
            // What Copy Image would put on the pasteboard, without putting it
            // there: the picture at an address, read as the menu reads it.
            guard Store.testing else {
                answer(["error": "image-data only works on a --test run"])
                return
            }
            guard let tab = (request["id"] as? String)
                .flatMap({ id in browser.tabs.first { $0.id.uuidString.lowercased().hasPrefix(id) } }) ?? browser
                .active,
                let text = request["url"] as? String,
                let url = URL(string: text)
            else {
                answer(["error": "image-data needs a url"])
                return
            }
            Task {
                let data = await browser.imageData(at: url, in: tab)
                let image = data.flatMap { NSImage(data: $0) }
                answer([
                    "bytes": data?.count ?? 0,
                    "image": image.map { [Int($0.size.width), Int($0.size.height)] } ?? [],
                ])
            }

        case "find":
            // Find on Page as typed into its bar, then Next or Previous
            // pressed, and what the bar says once the page has answered.
            guard Store.testing else {
                answer(["error": "find only works on a --test run"])
                return
            }
            let start = Date()
            browser.finding = true
            browser.matchCase = request["case"] as? Bool ?? false
            browser.wholeWords = request["words"] as? Bool ?? false
            // The same words again would count as Next, as they do in the bar.
            let text = request["text"] as? String ?? ""
            if browser.needle != text {
                browser.needle = text
            }
            for _ in 0..<(request["next"] as? Int ?? 0) {
                browser.look(forward: true)
            }
            for _ in 0..<(request["back"] as? Int ?? 0) {
                browser.look(forward: false)
            }
            func settled(_ tries: Int) {
                let status = browser.findStatus
                if (status != nil && !browser.findBusy) || tries > 200 {
                    answer(["status": status ?? "", "ms": Int(Date().timeIntervalSince(start) * 1000)])
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { settled(tries + 1) }
            }
            settled(0)
        case "translate":
            // Translate Page on a tab, as its menu does, answered once the
            // first pass is in (what it measured); original puts it back;
            // state is the tab's sign, its frames, the last page menu and
            // the languages always translated; always/never LANG are the
            // sign's Always Translate. Changing anything: test runs only.
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let action = request["action"] as? String ?? "start"
            guard Store.testing || ["state", "start", "original"].contains(action) else {
                answer(["error": "translate \(action) only works on a --test run"])
                return
            }
            let state: () -> [String: Any] = {
                var mark: [String: Any] = [:]
                if let m = tab.translation {
                    mark = ["from": m.from ?? "", "to": m.to]
                    switch m.phase {
                    case .working:
                        mark["phase"] = "working"
                    case .done:
                        mark["phase"] = "done"
                    case .failed(let message):
                        mark["phase"] = "failed"
                        mark["message"] = message
                    }
                }
                return [
                    "enabled": PageTranslator.enabled,
                    "available": PageTranslator.available,
                    "mark": mark,
                    "running": tab.translator != nil,
                    "frames": tab.translateFrames.count,
                    "report": tab.translator?.report ?? [:],
                    "menu": tab.built?.translateItem()?.title ?? "",
                    "always": browser.prefs.translateAlways.sorted(),
                    "tabAlways": tab.translateLanguages.sorted(),
                    "wake": tab.translateOnWake?.to ?? "",
                    "shy": tab.shy,
                ]
            }
            switch action {
            case "original":
                tab.translator?.end(restore: true)
                answer(state())
            case "state":
                answer(state())
            case "toggle":
                // What choosing the page menu's item does.
                guard let item = tab.built?.translateItem() else {
                    answer(["error": "no Translate Page item"])
                    return
                }
                tab.built?.perform(item.action, with: item)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { answer(state()) }
            case "always", "never":
                guard let code = request["lang"] as? String else {
                    answer(["error": "translate always|never LANG"])
                    return
                }
                tab.setAlwaysTranslates(code, action == "always")
                answer(state())
            default:
                let target = (request["lang"] as? String).map(Locale.Language.init(identifier:)) ?? PageTranslator
                    .preferredTarget
                if PageTranslator.start(tab, to: target, done: { report in
                    var reply = state()
                    reply["report"] = report
                    answer(reply)
                }) == nil {
                    return
                }
            }

        case "visible":
            // Refused: it lent the tab to a window of its own, off every
            // screen, so that WebKit would count the page as seen. No bench
            // verb makes a window for now, off screen or not, after windows
            // reached a screen during test runs; what needs a page to be
            // seen is checked on a release candidate instead.
            answer(
                [
                    "error": "visible is switched off: it made a window, and no bench verb makes one for now — check this on a release candidate",
                ]
            )

        case "ai":
            // The AI add-on's requests against a stand-in on this Mac: "mock"
            // points every provider at it, "key" keeps a made-up key for the
            // run (in memory), "ask" sends one question and gives back the
            // whole answer or the error. Only on a SEARCH_PROBE run, and only
            // ever to the loopback address.
            guard Store.testing else {
                answer(["error": "ai only works on a --test run"])
                return
            }
            switch request["action"] as? String {
            case "mock":
                guard let url = (request["url"] as? String).flatMap(URL.init(string:)),
                      ["127.0.0.1", "localhost", "::1"].contains(url.host() ?? "")
                else {
                    answer(["error": "ai mock needs an address on this Mac"])
                    return
                }
                AIProvider.mock = url
                answer(["mock": url.absoluteString])
            case "key":
                guard let provider = (request["provider"] as? String).flatMap(AIProvider.init(rawValue:)),
                      let key = request["key"] as? String
                else {
                    answer(["error": "ai key PROVIDER KEY"])
                    return
                }
                let saved = AIKeys.save(key, for: provider)
                answer(["saved": "\(saved)", "hint": AIKeys.hint(for: provider) ?? ""])
            case "ask":
                guard let provider = (request["provider"] as? String).flatMap(AIProvider.init(rawValue:)) else {
                    answer(["error": "ai ask PROVIDER MODEL TEXT"])
                    return
                }
                let model = request["model"] as? String ?? provider.defaultModel
                let stream = AIClient.shared.stream(
                    provider,
                    model: model,
                    system: "You are a test.",
                    messages: [AIMessage(
                        role: .user,
                        text: request["text"] as? String ?? ""
                    )],
                    key: AIKeys.key(for: provider)
                )
                Task { @MainActor in
                    var text = "", pieces = 0
                    do {
                        for try await piece in stream {
                            text += piece
                            pieces += 1
                        }
                        answer(["text": text, "pieces": pieces])
                    } catch {
                        answer(["error": error.localizedDescription, "text": text])
                    }
                }
            case "signin":
                // OpenRouter's sign-in, against the stand-in: the tab it opens,
                // and a moment later whether a key is kept.
                AISignIn.start(in: browser)
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    answer([
                        "kept": AIKeys.hint(for: .openRouter) ?? "",
                        "waiting": AISignIn.waiting,
                        "tabs": browser.tabs.count,
                    ])
                }
            case "engine":
                // A test run's engine (engine.sh, signed ad-hoc) and a folder
                // of models shared between test worlds; then the state.
                if let path = request["path"] as? String {
                    AIEngine.shared.stop()
                    AIEngine.testEngine = URL(fileURLWithPath: path)
                }
                if let models = request["models"] as? String {
                    AIEngine.testModels = URL(
                        fileURLWithPath: models,
                        isDirectory: true
                    )
                }
                AIEngine.shared.refreshState()
                let running = AIEngine.shared.running
                answer([
                    "state": "\(AIEngine.shared.state)",
                    "available": AIEngine.shared.available,
                    "trusted": AIEngine.testEngine.map { AIEngine.trusted($0) } ?? false,
                    "pid": Int(running.pid),
                    "ready": running.ready,
                ])
            case "use":
                // The add-on on, answered by this provider (and model).
                guard let provider = (request["provider"] as? String).flatMap(AIProvider.init(rawValue:)) else {
                    answer(["error": "ai use PROVIDER [MODEL]"])
                    return
                }
                browser.prefs.ai = true
                browser.prefs.aiProvider = provider
                if let model = request["model"] as? String {
                    browser.prefs.setAIModel(model, for: provider)
                }
                answer(["provider": provider.rawValue, "model": browser.prefs.aiModel(for: provider)])
            case "summarize", "question":
                // The menu's Summarize Page or Ask About This Page… on a tab,
                // then — for a question — the question typed and sent.
                guard let tab = find(request, in: browser) else {
                    answer(missing(request))
                    return
                }
                browser.select(tab)
                if request["action"] as? String == "summarize" {
                    browser.summarizePage()
                } else {
                    browser.askAboutPage()
                }
                if let text = request["text"] as? String {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        browser.assisting?.draft = text
                        browser.assisting?.submit()
                    }
                }
                answer(["open": browser.assisting != nil])
            case "agree":
                browser.assisting?.agree()
                answer(["open": browser.assisting != nil])
            case "state":
                guard let assistant = browser.assisting else {
                    answer(["open": false])
                    return
                }
                answer([
                    "open": true,
                    "reading": assistant.reading,
                    "notice": assistant.notice ?? "",
                    "trouble": assistant.trouble ?? "",
                    "addressed": assistant.addressed,
                    "place": assistant.place,
                    "turns": assistant.turns.map {
                        [
                            "question": $0.question ?? "",
                            "answer": $0.answer,
                            "done": $0.done,
                            "failed": $0.failed ?? "",
                            "strays": $0.strays,
                        ] as [String: Any]
                    },
                ])
            case "picture":
                // The panel as it stands, and Settings › AI, drawn off screen
                // to PNGs — no window.
                guard let path = request["path"] as? String else {
                    answer(["error": "ai picture PATH"])
                    return
                }
                var made: [String] = []
                func draw<V: View>(_ view: V, _ file: String) {
                    let renderer = ImageRenderer(content: view.padding(20).background(Palette.wash))
                    renderer.scale = 2
                    guard let image = renderer.nsImage,
                          let tiff = image.tiffRepresentation,
                          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                    else {
                        return
                    }
                    let url = URL(fileURLWithPath: path).appendingPathComponent(file)
                    if (try? png.write(to: url)) != nil {
                        made.append(url.path)
                    }
                }
                if let assistant = browser.assisting {
                    draw(
                        AssistantPanel(browser: browser, assistant: assistant, drawn: true),
                        "ai-panel.png"
                    )
                }
                draw(
                    AISettings(browser: browser, prefs: browser.prefs, drawn: true).frame(width: 440),
                    "ai-settings.png"
                )
                answer(["made": made])
            case "read":
                // What of the page would go to the model, and nothing sent.
                guard let tab = find(request, in: browser) else {
                    answer(missing(request))
                    return
                }
                Task { @MainActor in
                    guard let read = await AIPage.read(tab) else {
                        answer(["error": "nothing to read"])
                        return
                    }
                    Bench.aiRead = read
                    answer(["title": read.title, "text": read.text, "links": read.links.count, "cut": read.cut])
                }
            case "check":
                // The last page read, and an answer checked against it.
                guard let read = Bench.aiRead, let text = request["text"] as? String else {
                    answer(["error": "ai read a page first, then ai check TEXT"])
                    return
                }
                answer(["strays": AIPage.strays(in: text, from: read)])
            default:
                answer(["error": "ai mock URL | key PROVIDER KEY | ask PROVIDER MODEL TEXT | read ID | check TEXT"])
            }

        case "notifications":
            // What a test run would have posted, and every site's answer.
            guard Store.testing else {
                answer(["error": "notifications only works on a --test run"])
                return
            }
            answer([
                "recorded": SiteNotifications.shared.recorded,
                "choices": SiteNotifications.choices,
                "asking": browser.asking.map { "\($0.host) \($0.wants)" } ?? "",
            ])

        case "answer":
            guard Store.testing else {
                answer(["error": "answer only works on a --test run"])
                return
            }
            switch request["with"] as? String {
            case "once":
                browser.allowCaptureOnce()
            case "always":
                browser.allowCapture()
            case "no":
                browser.denyCapture()
            case "screen":
                browser.shareScreen()
            case "window":
                browser.shareWindow()
            case "noscreen":
                browser.denyShare()
            default:
                answer(["error": "answer once|always|no|screen|window|noscreen"])
                return
            }
            answer([
                "asking": browser.asking.map { "\($0.host) \($0.wants)" } ?? "",
                "locationAnswered": Browser.locationAnswered ?? "",
                "displayAnswered": Browser.displayAnswered as Any? ?? NSNull(),
            ])

        case "cards":
            // Saved cards and addresses (Cards.swift), test runs only: their
            // shelf is the run's memory, never a keychain. "on": the switch.
            // "add": a made-up card {number, exp, holder}; "address": one
            // {name, street, city, postalCode, country}. "paymentOrigin": an
            // origin to count as a payment service's (a local frame standing
            // in for Stripe's). "forget": every card, address and yes gone.
            // "proofAge": the last yes that many seconds old. "pick": the
            // list's card row by number. "keep"/"drop"/"never": the save
            // question's buttons. The answer: the cards (titles only), the
            // list's card and address rows, the question's card, and how
            // many times a fill asked for Touch ID (answered as `ui confirm`
            // says).
            guard Store.testing else {
                answer(["error": "cards only works on a --test run"])
                return
            }
            if let on = request["on"] as? Bool {
                browser.prefs.fillsCards = on
            }
            if let origin = request["paymentOrigin"] as? String {
                CardGate.testPaymentOrigins.insert(origin)
            }
            if request["forget"] as? Bool == true {
                CardKeeper.shelf.cards().forEach { CardKeeper.shelf.remove(card: $0.id) }
                CardKeeper.shelf.addresses().forEach { CardKeeper.shelf.remove(address: $0.id) }
                CardKeeper.never = []
                CardProof.forget()
                CardGate.testPaymentOrigins = []
                browser.dropCardOffer()
            }
            if let age = request["proofAge"] as? Double {
                age == 0 ? CardProof.forget() : CardProof.age(age)
            }
            if let add = request["add"] as? [String: String] {
                guard let number = add["number"].flatMap(CardNumber.clean),
                      let expiry = add["exp"].flatMap(CardExpiry.parse),
                      CardKeeper.shelf.keep(
                          CardSecret(number: number, holder: add["holder"] ?? "", expiry: expiry),
                          nickname: add["nickname"] ?? "",
                          replacing: nil
                      ) != nil
                else {
                    answer(["error": "not a card"])
                    return
                }
            }
            if let add = request["address"] as? [String: String] {
                let place = SavedAddress(
                    name: add["name"] ?? "",
                    street: add["street"] ?? "",
                    city: add["city"] ?? "",
                    postalCode: add["postalCode"] ?? "",
                    country: add["country"] ?? "",
                    countryName: SavedAddress.countryName(add["country"] ?? ""),
                    email: add["email"] ?? ""
                )
                CardKeeper.shelf.keep(place)
            }
            if request["keep"] as? Bool == true {
                browser.keepCardOffer()
            }
            if request["drop"] as? Bool == true {
                browser.dropCardOffer()
            }
            if request["never"] as? Bool == true {
                browser.neverCardOffer()
            }
            if let pick = request["pick"] as? Int {
                guard let list = browser.suggesting,
                      list.cards.indices.contains(pick)
                else {
                    answer(["error": "no card row \(pick)"])
                    return
                }
                browser.choose(list.cards[pick])
            }
            let list = browser.suggesting
            answer([
                "on": browser.prefs.fillsCards,
                "cards": CardKeeper.shelf.cards().map(\.title),
                "addresses": CardKeeper.shelf.addresses().count,
                "shown": list != nil,
                "rows": list?.cards.map(\.title) ?? [],
                "contacts": list?.contacts.map(\.title) ?? [],
                "framed": list?.frame != nil,
                "offer": browser.cardOffering?.title ?? "",
                "never": CardKeeper.never.sorted(),
                "proofs": CardProof.asked,
                "asking": CardProof.asking,
            ])

        case "accounts":
            // The list under the sign-in box the caret is in — passkeys, then
            // passwords — and, with "pick", a click on its row by number,
            // counted from 0. Only on a SEARCH_PROBE run: it would sign in.
            // Also the name the save question would keep ("offer"), and,
            // with "forget", every login this test world kept — its own
            // label's, never another world's or the real one's. "keep" is
            // the save question's Save.
            // "prove": Settings › Passwords › Ask for Touch ID before
            // filling, switched; "proofAge": the last yes made that many
            // seconds old (0 forgets it). Every answer says how many times
            // a fill has asked ("proofs") — answered as `ui confirm`
            // says, never by the Mac's own question.
            guard Store.testing else {
                answer(["error": "accounts only works on a --test run"])
                return
            }
            if let on = request["prove"] as? Bool {
                browser.prefs.asksBeforeFilling = on
            }
            if let age = request["proofAge"] as? Double {
                age == 0 ? Vault.FillProof.forget() : Vault.FillProof.age(age)
            }
            // "proveError": the Mac says it can't ask, for this reason
            // ("passcodeNotSet", "invalidContext"; "" for the real answer).
            if let reason = request["proveError"] as? String {
                Vault.cannotAsk = ["passcodeNotSet": .passcodeNotSet, "invalidContext": .invalidContext][reason]
            }
            if request["keep"] as? Bool == true {
                browser.keepOffer()
            }
            // "fillOn": a made-up password ("fillWith") into the tab in front,
            // for that page only, as a pick hands it over (Tab.fill), and
            // whether the page took it.
            if let on = request["fillOn"] as? String, let page = URL(string: on) {
                guard let tab = browser.active else {
                    answer(["error": "no tab"])
                    return
                }
                tab
                    .fill(user: "", password: request["fillWith"] as? String ?? "", onlyOn: page) {
                        answer(["filled": $0])
                    }
                return
            }
            if request["forget"] as? Bool == true {
                Vault.all().forEach { Vault.forget(host: $0.host, user: $0.user) }
                browser.dropOffer()
            } else if let user = request["forget"] as? String {
                // One account's, as Settings › Passwords forgets it: "" is
                // the login kept under no name.
                Vault.all().filter { $0.user == user }.forEach { Vault.forget(host: $0.host, user: $0.user) }
            }
            let offer: [String: Any] = browser.offering.map {
                [
                    "user": $0.login.user,
                    "host": $0.login.host,
                    "changed": $0.changed,
                ]
            } ?? [:]
            // Every account this world keeps, by name, without a secret.
            let users = Vault.all().map(\.user)
            let proofs: [String: Any] = [
                "proofs": Vault.FillProof.asked,
                "asking": Vault.FillProof.asking,
                "fresh": Vault.FillProof.fresh(),
                "prove": browser.prefs.asksBeforeFilling,
            ]
            guard let list = browser.suggesting else {
                answer(["shown": false, "offer": offer, "kept": users.count, "users": users].merging(proofs) { a, _ in
                    a
                })
                return
            }
            // A pick in a probe must address the same account as the drawn row.
            let choices = list.choices
            let rows = choices.compactMap { choice -> [String: String]? in
                switch choice {
                case .passkey(let key):
                    ["passkey": key.label]
                case .login(let login):
                    ["login": login.user]
                case .apple(let login):
                    ["apple": login.user]
                default:
                    nil
                }
            }
            if let press = request["press"] as? [Double], press.count == 2 {
                // A press and a release at a point of the window, from its
                // top-left, handed to whatever the window says is there — the
                // way a click on a row reaches the list, without the pointer.
                guard let window = browser.window, let frame = window.contentView?.superview else {
                    answer(["error": "no window"])
                    return
                }
                let point = NSPoint(x: press[0], y: Double(window.frame.height) - press[1])
                guard let target = frame.hitTest(frame.convert(point, from: nil))
                else {
                    answer(["error": "nothing there"])
                    return
                }
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard let event = NSEvent.mouseEvent(
                        with: type,
                        location: point,
                        modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber,
                        context: nil,
                        eventNumber: 0,
                        clickCount: 1,
                        pressure: 1
                    )
                    else {
                        continue
                    }
                    if type == .leftMouseDown {
                        target.mouseDown(with: event)
                    } else {
                        target.mouseUp(with: event)
                    }
                }
                // What it reached and who has the keys after: a hidden
                // probe's SwiftUI button never fires, so the pick itself is
                // `pick`'s to check.
                answer([
                    "pressed": "\(type(of: target))",
                    "responder": window.firstResponder.map { "\(type(of: $0))" } ?? "",
                ])
                return
            }
            // "lit": ↓ that many times and Return, as App.take hands the
            // keys to the list under the box.
            if let lit = request["lit"] as? Int {
                for _ in 0..<lit {
                    _ = browser.moveChoice(by: 1)
                }
                _ = browser.takeLitChoice()
            }
            if let pick = request["pick"] as? Int {
                guard rows.indices.contains(pick) else {
                    answer(["error": "no row \(pick)"])
                    return
                }
                switch choices[pick] {
                case .passkey(let key):
                    browser.choose(key)
                case .login(let login):
                    browser.choose(login)
                case .apple(let login):
                    browser.choose(login)
                default:
                    break
                }
            }
            var out: [String: Any] = [
                "shown": true,
                "rows": rows,
                "nameOnly": list.nameOnly,
                "wide": list.wide,
                "offer": offer,
                "kept": users.count,
                "users": users,
                "spot": [list.spot.minX, list.spot.minY, list.spot.width, list.spot.height],
            ]
            out.merge(proofs) { a, _ in a }
            // What the name box said it holds, and the rows that leaves drawn
            // (none: the list stepped aside), Search's own and Apple's by
            // name, for the narrowing as you type.
            out["typed"] = list.typed
            out["drawn"] = (browser.suggestionShown?.choices ?? []).compactMap { choice -> String? in
                switch choice {
                case .login(let login):
                    login.user
                case .apple(let login):
                    login.user
                default:
                    nil
                }
            }
            // With Split View's stage, the card as drawn, in the window from
            // its top-left, and the page-sized box it hangs in.
            if let drawn = PaneStage.accountCard() {
                func box(_ r: CGRect) -> [Double] {
                    [r.minX, r.minY, r.width, r.height].map { Double($0) }
                }
                out["card"] = box(drawn.card)
                out["host"] = box(drawn.host)
            }
            answer(out)

        case "icons":
            // The column as icons only (SideIcons.swift): "on" turns it on or
            // off as Settings' Icons only does; the answer is every tile the
            // column has drawn — where, in the window from its top-left, and
            // its tooltip — and the pairs among them. Test runs only.
            guard Store.testing else {
                answer(["error": "icons only works on a --test run"])
                return
            }
            if let on = request["on"] as? Bool {
                browser.prefs.tabsLayout = on ? .icons : .left
            }
            // "opened": the titles over the page, as the pointer on the icons
            // opens them (Fold.followIcons), held there for the look.
            if let opened = request["opened"] as? Bool {
                Bench.iconsHeld = opened
                browser.prefs.iconsOpened = opened
                if !opened {
                    IconTitles.clear()
                }
            }
            let waits = request["on"] != nil || request["opened"] != nil
            DispatchQueue.main.asyncAfter(deadline: .now() + (waits ? 0.6 : 0)) {
                let named = Dictionary(uniqueKeysWithValues: browser.tabs.map { ($0.id, Bench.short($0)) })
                let tiles = IconTiles.frames.compactMap { id, frame -> [String: Any]? in
                    guard let short = named[id] else {
                        return nil
                    }
                    return [
                        "id": short,
                        "frame": [frame.minX, frame.minY, frame.width, frame.height].map(Double.init),
                        "tip": IconTiles.tips[id] ?? "",
                        "pair": IconTiles.pairs[id].flatMap { named[$0] } ?? "",
                    ]
                }.sorted { (($0["frame"] as? [Double])?[1] ?? 0) < (($1["frame"] as? [Double])?[1] ?? 0) }
                func titled(_ frames: [Tab.ID: CGRect]) -> [[String: Any]] {
                    frames.compactMap { id, frame in
                        guard let short = named[id] else {
                            return nil
                        }
                        return [
                            "id": short,
                            "frame": [frame.minX, frame.minY, frame.width, frame.height].map(Double.init),
                        ]
                    }.sorted { (($0["frame"] as? [Double])?[1] ?? 0) < (($1["frame"] as? [Double])?[1] ?? 0) }
                }
                answer([
                    "on": browser.prefs.iconColumn,
                    "layout": browser.prefs.tabsLayout.rawValue,
                    "opened": browser.prefs.iconsOpened,
                    "columnWidth": Double(browser.prefs.columnWidth),
                    "sideWidth": Double(browser.prefs.sideWidth),
                    "tiles": tiles,
                    "titles": titled(IconTitles.frames),
                    "pinTitles": titled(IconTitles.pins),
                    "lights": (browser.window ?? Links.window).map(Bench.lights(of:)) ?? [],
                ])
            }

        case "appleoffer":
            // The rows about Apple Passwords under a sign-in box. First,
            // "Use your Apple passwords?" (ApplePasswordsOffer),
            // which a test run never shows unless asked here. "asks": offer as a
            // person would see it, with a stand-in for Apple's helper that
            // only counts its starts (Apple's own is never run from a test).
            // "helper": false, as on a Mac without it. "show"/"drop": the row
            // up under the tab in front, or the list taken down. "use",
            // "never": its row or its ✕ clicked. "forget": never offered.
            guard Store.testing else {
                answer(["error": "appleoffer only works on a --test run"])
                return
            }
            if let on = request["asks"] as? Bool {
                ApplePasswordsOffer.benchAsks = on
                if on, browser.applePasswords.standIn == nil {
                    let link = StandInLink()
                    browser.applePasswords = ApplePasswords(makeLink: { link })
                    browser.applePasswords.standIn = link
                }
            }
            if let on = request["helper"] as? Bool {
                ApplePasswordsOffer.benchHelper = on
            }
            if request["forget"] as? Bool == true {
                browser.applePasswordsOffer.forget()
                browser.prefs.applePasswords = false
            }
            if let site = request["show"] as? String, let tab = browser.activeID {
                browser.testOffer(on: tab, site: site, age: request["age"] as? Double ?? 1)
            }
            // "open": "Open Passwords App" up under a box of the tab in front,
            // for that host, as lookUpApple puts it once a paired helper has
            // answered: alone, or under made-up accounts kept for the host
            // ("names"). "spot": the box, [x, y, w, h] in the page's points.
            // A test run never pairs with Apple's helper, so the list is put up
            // as the answer would put it. "pick": its row clicked.
            if let host = request["open"] as? String, let tab = browser.activeID {
                let at = request["spot"] as? [Double] ?? [40, 120, 280, 30]
                guard at.count == 4 else {
                    answer(["error": "spot is [x, y, w, h]"])
                    return
                }
                let names = request["names"] as? [String] ?? []
                var list = Browser.Suggesting(
                    tab: tab,
                    spot: CGRect(x: at[0], y: at[1], width: at[2], height: at[3]),
                    logins: [],
                    host: host,
                    clear: false,
                    apple: names.map { AppleLogin(user: $0, sites: [host]) },
                    appleHost: host,
                    appleOpen: true
                )
                list.shown = Date().addingTimeInterval(-(request["age"] as? Double ?? 1))
                browser.testSuggest(list)
            }
            if request["pick"] as? Bool == true {
                browser.openApplePasswordsApp()
            }
            if request["drop"] as? Bool == true {
                browser.testOffer(on: nil)
            }
            if request["use"] as? Bool == true {
                browser.useApplePasswords()
            }
            if request["never"] as? Bool == true {
                browser.neverOfferApplePasswords()
            }
            let offer = browser.applePasswordsOffer
            answer([
                "open": browser.suggesting?.appleOpen ?? false,
                "asks": ApplePasswordsOffer.benchAsks,
                "offered": offer.offered.sorted(),
                "unanswered": offer.store.integer(forKey: ApplePasswordsOffer.unansweredKey),
                "never": offer.store.bool(forKey: ApplePasswordsOffer.neverKey),
                "retired": offer.retired,
                "row": browser.suggesting?.appleOffer ?? "",
                "shown": browser.suggesting != nil,
                "on": browser.prefs.applePasswords,
                "pairing": browser.applePairing != nil,
                "state": "\(browser.applePasswords.state)",
                "standInStarts": (browser.applePasswords.standIn as? StandInLink)?.starts ?? 0,
            ])

        case "fill":
            // What the window spends on the page scrolling: the page's report
            // of where it is, STEPS times, 8 ms apart, each timed until the
            // run loop rests again — SwiftUI's update and Core Animation's
            // commit included. For the reading fill and what watches the tab.
            guard Store.testing else {
                answer(["error": "fill only works on a --test run"])
                return
            }
            guard let tab = browser.active else {
                answer(["error": "no tab"])
                return
            }
            let steps = request["steps"] as? Int ?? 200
            var times: [Double] = []
            @MainActor func step(_ n: Int) {
                guard n < steps else {
                    let sorted = times.sorted()
                    answer([
                        "steps": steps,
                        "median": sorted[sorted.count / 2],
                        "p90": sorted[sorted.count * 9 / 10],
                        "total": times.reduce(0, +),
                        "reading": tab.reading,
                    ])
                    return
                }
                let start = CACurrentMediaTime()
                // Down and back, half a percent at a time.
                let at = Double(n % 200 < 100 ? n % 100 : 100 - n % 100) / 100
                tab.scrolled(to: at * 4000, of: 4000)
                Bench.whenResting(since: start) { ms in
                    times.append(ms)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { step(n + 1) }
                }
            }
            step(0)

        case "peek":
            // A link's page in the peek panel over the tab in front, as a
            // shift-click on it would open it (see Peek.swift); "close" puts
            // it away. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "peek only works on a --test run"])
                return
            }
            if request["url"] as? String == "close" {
                browser.closePeek()
                answer(["peek": ""])
                return
            }
            // "pinch": two fingers spreading on the peek, a list of steps
            // ending as the fingers lift (see PageView.peekPinch).
            if let steps = request["pinch"] as? [Double] {
                guard let page = browser.peekTab?.built as? PageView else {
                    answer(["error": "no peek"])
                    return
                }
                page.peekPinch(.began, by: 0)
                for step in steps {
                    page.peekPinch(.changed, by: CGFloat(step))
                }
                let pinch = browser.peekPinch
                page.peekPinch(request["cancel"] as? Bool == true ? .cancelled : .ended, by: 0)
                answer(["pinch": Double(pinch), "peek": browser.peekTab?.address?.absoluteString ?? ""])
                return
            }
            // "dusk": whether the peek's page is darkened, and how its site
            // was seen (Darken pages, #2368).
            if request["dusk"] as? Bool == true {
                guard let peek = browser.peekTab else {
                    answer(["error": "no peek"])
                    return
                }
                answer([
                    "dusked": peek.dusked,
                    "duskNative": peek.duskNative.map { $0 ? "dark" : "light" } ?? "",
                    "peek": peek.address?.absoluteString ?? "",
                ])
                return
            }
            // "focus": the peek's page has the keys, as a click on it leaves
            // them (PageView.handedAsClick).
            if request["focus"] as? Bool == true {
                guard let page = browser.peekTab?.built else {
                    answer(["error": "no peek"])
                    return
                }
                PageView.handedAsClick = true
                page.window?.makeFirstResponder(page)
                PageView.handedAsClick = false
                answer(["keys": page.window?.firstResponder === page])
                return
            }
            // "js": run in the peek's page, in front or hidden.
            if let js = request["js"] as? String {
                guard let page = browser.peekTab?.built else {
                    answer(["error": "no peek"])
                    return
                }
                page.evaluateJavaScript(js) { value, error in
                    MainActor.assumeIsolated {
                        if let error {
                            answer(["error": error.localizedDescription])
                            return
                        }
                        answer(["value": Bench.plain(value)])
                    }
                }
                return
            }
            guard let tab = browser.active, let text = request["url"] as? String, let url = URL(string: text)
            else {
                answer(["error": "peek needs a tab in front and an address"])
                return
            }
            browser.peek(url, from: tab)
            answer(["peek": url.absoluteString])

        case "pull":
            // Two fingers sideways over the page: DX points in STEPS scroll
            // events spread over MS milliseconds, with a trackpad's phases,
            // handed to the page's view — for the swipe back and forward.
            // Reports where the tab is after. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "pull only works on a --test run"])
                return
            }
            guard let tab = browser.active, let web = tab.built, let dx = request["dx"] as? Double
            else {
                answer(["error": "pull needs a loaded tab and a distance"])
                return
            }
            let steps = max(2, request["steps"] as? Int ?? 10)
            let ms = max(1, request["ms"] as? Double ?? 200)
            let before = tab.address?.absoluteString ?? ""
            // Over the middle of the page. An event made here has no window,
            // so AppKit hands WebKit its screen point as the point in the
            // window: left where it starts, the pointer's, the page saw the
            // scroll only while the pointer happened to be over it. Put where
            // the page's middle is in its window, measured the way AppKit
            // measures a screen point (from the top of the main screen).
            let middle = web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil)
            let over = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - middle.y)
            // "dy": up or down along with it, spread the same way. "back":
            // drawn back this far after DX, in steps of its own, before the
            // fingers lift. "down": a flick down of that many points, let go
            // with its glide still going when the sideways one starts (#1389).
            let dy = request["dy"] as? Double ?? 0
            let back = request["back"] as? Double ?? 0
            let down = request["down"] as? Double ?? 0
            func send(_ phase: Int64, _ delta: Double, _ vertical: Double = 0, momentum: Int64 = 0) {
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: Int32(vertical),
                    wheel2: Int32(delta),
                    wheel3: 0
                ) else {
                    return
                }
                cg.location = over
                cg.setIntegerValueField(CGEventField(rawValue: 88)!, value: 1) // kCGScrollWheelEventIsContinuous
                cg.setIntegerValueField(CGEventField(rawValue: 99)!, value: phase) // kCGScrollWheelEventScrollPhase
                cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
                cg
                    .setIntegerValueField(
                        CGEventField(rawValue: 97)!,
                        value: Int64(delta)
                    ) // kCGScrollWheelEventPointDeltaAxis2
                cg
                    .setIntegerValueField(
                        CGEventField(rawValue: 96)!,
                        value: Int64(vertical)
                    ) // kCGScrollWheelEventPointDeltaAxis1
                if let event = NSEvent(cgEvent: cg) {
                    web.scrollWheel(with: event)
                }
            }
            var start = 0.0
            if down != 0 {
                send(1, 0)
                for _ in 1...4 {
                    send(2, 0, -down / 4)
                }
                send(4, 0)
                // The glide: on through the sideways gesture's start.
                for n in 0..<12 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.016 * Double(n + 1)) {
                        send(0, 0, -down / 8 * pow(0.85, Double(n + 1)), momentum: n == 0 ? 1 : (n == 11 ? 3 : 2))
                    }
                }
                start = 0.06
            }
            let backSteps = back > 0 ? max(2, steps / 2) : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + start) { send(1, 0) }
            for n in 1...(steps + backSteps) {
                DispatchQueue.main.asyncAfter(deadline: .now() + start + ms / 1000 * Double(n) / Double(steps)) {
                    if n <= steps {
                        send(2, dx / Double(steps), dy / Double(steps))
                    } else {
                        send(2, -(dx < 0 ? -1 : 1) * back / Double(backSteps))
                    }
                    if n == steps + backSteps {
                        send(4, 0)
                    }
                }
            }
            DispatchQueue.main
                .asyncAfter(deadline: .now() + start + ms / 1000 * Double(steps + backSteps) / Double(steps) + 1.2) {
                    answer(["before": before, "after": tab.address?.absoluteString ?? ""])
                }

        case "magnify":
            // The trackpad's pinch, as WebKit ends it: the page's scale set
            // around a point (in the view, from its top left), or read back
            // with no scale given. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "magnify only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser), let web = tab.built else {
                answer(missing(request))
                return
            }
            // ⌘+ and ⌘−'s kind: the page's own zoom, as View › Zoom In sets it.
            if let zoom = request["zoom"] as? Double {
                tab.magnify(to: CGFloat(zoom))
            }
            // `by`: ⌘+ (1.1) and ⌘− as they step; `reset`: ⌘0.
            if let by = request["by"] as? Double {
                tab.magnify(by: CGFloat(by))
            }
            if request["reset"] as? Bool == true {
                tab.resetZoom()
            }
            if let scale = request["scale"] as? Double {
                let x = request["x"] as? Double ?? Double(web.bounds.midX)
                let y = request["y"] as? Double ?? Double(web.bounds.midY)
                web.setMagnification(
                    CGFloat(scale),
                    centeredAt: NSPoint(x: x, y: web.isFlipped ? y : Double(web.bounds.height) - y)
                )
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                answer([
                    "magnification": Double(web.magnification),
                    "zoom": Double(web.pageZoom),
                    "size": [Double(web.bounds.width), Double(web.bounds.height)],
                    "pdf": tab.showsPDF,
                ])
            }

        case "wheel":
            // Two fingers on the trackpad over the page, any way: DX, DY
            // points in STEPS events over MS milliseconds, with a trackpad's
            // phases and, if asked, a glide after. Only on a SEARCH_PROBE run.
            guard Store.testing else {
                answer(["error": "wheel only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser), let web = tab.built else {
                answer(missing(request))
                return
            }
            let dx = request["dx"] as? Double ?? 0, dy = request["dy"] as? Double ?? 0
            let steps = max(2, request["steps"] as? Int ?? 10)
            let ms = max(1, request["ms"] as? Double ?? 200)
            let glide = request["glide"] as? Int ?? 0
            let middle = web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil)
            let over = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - middle.y)
            func send(_ phase: Int64, _ momentum: Int64, _ x: Double, _ y: Double) {
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: Int32(y),
                    wheel2: Int32(x),
                    wheel3: 0
                ) else {
                    return
                }
                cg.location = over
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: x)
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(y))
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(x))
                if let event = NSEvent(cgEvent: cg) {
                    web.scrollWheel(with: event)
                }
            }
            send(128, 0, 0, 0)
            send(1, 0, 0, 0)
            let each = ms / 1000 / Double(steps)
            // "lead" / "leadX": initial deltas in three events first, a gesture
            // setting off slightly one way before continuing another.
            let lead = request["lead"] as? Double ?? 0
            let leadX = request["leadX"] as? Double ?? 0
            let leadSteps = (lead == 0 && leadX == 0) ? 0 : 3
            for _ in 0..<leadSteps {
                send(2, 0, leadX / 3, lead / 3)
            }
            for n in 1...steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + each * Double(n)) {
                    send(2, 0, dx / Double(steps), dy / Double(steps))
                    if n == steps {
                        send(4, 0, 0, 0)
                    }
                }
            }
            for n in 0..<glide {
                DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000 + 0.016 * Double(n + 1)) {
                    let k = pow(0.85, Double(n + 1))
                    send(0, n == 0 ? 1 : (n == glide - 1 ? 3 : 2), dx / Double(steps) * k, dy / Double(steps) * k)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000 + 0.016 * Double(glide) + 0.5) {
                answer(["ok": true])
            }

        case "topstroke":
            // Two fingers up or down (DY), or sideways (DX), over the row of
            // tabs across the top, at "x" points along the run (its middle
            // without), handed in as AppKit hands a trackpad's events: to the
            // space swipe's monitor first, then to the view under them. Says
            // how far every scroll view there moved up or down at most while
            // the fingers went, and where it rests after, with the run's frame
            // before and after. Nothing is shown or brought forward. Test runs only.
            guard Store.testing else {
                answer(["error": "topstroke only works on a --test run"])
                return
            }
            guard let window = browser.window, let frame = window.contentView?.superview, !browser.prefs.sidebar
            else {
                answer(["error": "topstroke needs the tabs across the top"])
                return
            }
            let run = browser.topRun.frame
            let height = Double(window.frame.height)
            let x = request["x"].flatMap { $0 as? Double }.map { Double(run.minX) + $0 } ?? Double(run.midX)
            let y = request["y"] as? Double ?? Double(run.midY)
            let point = NSPoint(x: x, y: height - y)
            let dx = request["dx"] as? Double ?? 0, dy = request["dy"] as? Double ?? 0
            let steps = max(2, request["steps"] as? Int ?? 10)
            let ms = max(1, request["ms"] as? Double ?? 200)
            func scrolls(in view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
            }
            let under = scrolls(in: frame).filter { $0.convert($0.bounds, to: nil).contains(point) }
            let start = under.map { $0.contentView.bounds.origin }
            var most = under.map { _ in 0.0 }
            var mostX = under.map { _ in 0.0 }
            let before = run
            let screen = window.convertPoint(toScreen: point)
            let over = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - screen.y)
            func look() {
                for (k, view) in under.enumerated() {
                    let now = view.contentView.bounds.origin
                    most[k] = max(most[k], abs(Double(now.y - start[k].y)))
                    mostX[k] = max(mostX[k], abs(Double(now.x - start[k].x)))
                }
            }
            func send(_ phase: Int64, _ momentum: Int64, _ x: Double, _ y: Double) {
                guard let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 2,
                    wheel1: Int32(y),
                    wheel2: Int32(x),
                    wheel3: 0
                ) else {
                    return
                }
                cg.location = over
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
                cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: x)
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(y))
                cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(x))
                guard let event = NSEvent(cgEvent: cg) else {
                    return
                }
                if !SpaceSwipe.shared.feed(event, in: window, at: point) {
                    frame.hitTest(frame.convert(point, from: nil))?.scrollWheel(with: event)
                }
                look()
            }
            send(128, 0, 0, 0)
            send(1, 0, 0, 0)
            let each = ms / 1000 / Double(steps)
            var swiped = 0.0
            for n in 1...steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + each * Double(n)) {
                    send(2, 0, dx / Double(steps), dy / Double(steps))
                    swiped = max(swiped, abs(Double(browser.spaceSwipe)))
                    if n == steps {
                        send(4, 0, 0, 0)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000 + 0.8) {
                look()
                answer(
                    [
                        "scrolls": under.enumerated().map { k, view -> [String: Any] in
                            let rect = view.convert(view.bounds, to: nil)
                            return [
                                "rect": [
                                    Double(rect.minX),
                                    height - Double(rect.maxY),
                                    Double(rect.width),
                                    Double(rect.height),
                                ],
                                "content": [
                                    Double(view.documentView?.frame.width ?? 0),
                                    Double(view.documentView?.frame.height ?? 0),
                                ],
                                "mostY": most[k],
                                "mostX": mostX[k],
                                "restY": Double(view.contentView.bounds.origin.y - start[k].y),
                                "restX": Double(view.contentView.bounds.origin.x - start[k].x),
                                "vertical": view.verticalScrollElasticity.rawValue,
                                "horizontal": view.horizontalScrollElasticity.rawValue,
                            ]
                        },
                        "run": [Double(before.minX), Double(before.minY), Double(before.width), Double(before.height)],
                        "runAfter": [
                            Double(browser.topRun.frame.minX),
                            Double(browser.topRun.frame.minY),
                            Double(browser.topRun.frame.width),
                            Double(browser.topRun.frame.height),
                        ],
                        "overflowing": browser.topRun.overflowing,
                        "spaceSwipe": swiped,
                    ]
                )
            }

        case "columnscroll":
            // The column's rows and their scroll (Side.swift, idea 443): the
            // room under the pins, what the rows add up to and measure,
            // whether they scroll, and where. "wheel": DY points of a mouse
            // wheel, handed to whatever lies under the middle of the column
            // ("y" from the window's top) as AppKit would hand it, so a row
            // that swallowed the wheel would show. Positive goes down the
            // list. Nothing is shown or brought forward. Test runs only.
            guard Store.testing else {
                answer(["error": "columnscroll only works on a --test run"])
                return
            }
            guard let window = browser.window ?? Links.window,
                  let frame = window.contentView?.superview,
                  browser.prefs.sidebar
            else {
                answer(["error": "columnscroll needs the tabs down the side"])
                return
            }
            let width = Double(browser.prefs.columnWidth), whole = Double(window.frame.width)
            let onRight = browser.prefs.sidePosition == .right
            func scrolls(in view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
            }
            func column() -> NSScrollView? {
                scrolls(in: frame).first { view in
                    let rect = view.convert(view.bounds, to: nil)
                    return rect.height > 60 && Double(rect.width) <= width + 1
                        && (onRight ? Double(rect.minX) >= whole - width - 1 : Double(rect.maxX) <= width + 1)
                }
            }
            func report() {
                var out: [String: Any] = [
                    "measured": SideBar.measured.mapValues(Double.init),
                    "height": Double(window.frame.height),
                    "scrolls": false,
                    "lines": KeepLine.drawn,
                ]
                out["all"] = scrolls(in: frame).map { view in
                    let rect = view.convert(view.bounds, to: nil)
                    return [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
                }
                if let scroll = column(), let document = scroll.documentView {
                    out["scrolls"] = true
                    out["offset"] = Double(scroll.contentView.bounds.minY)
                    out["visible"] = Double(scroll.contentView.bounds.height)
                    out["content"] = Double(document.frame.height)
                    // The scroll's room from the window's top, as the rows
                    // are drawn (SideBar.liveRow), for "live" to be checked in it.
                    let rect = scroll.convert(scroll.bounds, to: nil)
                    out["room"] = [Double(window.frame.height - rect.maxY), Double(window.frame.height - rect.minY)]
                }
                out["window"] = SideBar.window.mapValues(Double.init)
                if let id = browser.activeID, let live = SideBar.liveRows[id] {
                    out["live"] = [Double(live.minY), Double(live.maxY)]
                }
                if let row = SideBar.newTabRow {
                    out["newTab"] = [Double(row.minY), Double(row.maxY)]
                }
                if let (label, wants) = AddressLine.drawn, let line = AddressLine.drawnLine {
                    out["address"] = [
                        "label": [Double(label.minX), Double(label.maxX)],
                        "line": [Double(line.minX), Double(line.maxX)],
                        "wants": Double(wants),
                        // full, centred or Arc's pill (#2578).
                        "look": AddressLine.drawnLook?.rawValue ?? "",
                    ]
                }
                answer(out)
            }
            // "peek": the column folded away (⌘S) and out over the page, as
            // the pointer at the edge brings it, or back in and unfolded.
            if let out = request["peek"] as? Bool {
                if out != browser.folded {
                    browser.toggleFold()
                }
                browser.peek(out)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { report() }
                return
            }
            guard let dy = request["wheel"] as? Double else {
                report()
                return
            }
            let x = onRight ? whole - width / 2 : width / 2
            let y = request["y"] as? Double ?? Double(window.frame.height) / 2
            let point = NSPoint(x: x, y: Double(window.frame.height) - y)
            guard let under = frame.hitTest(frame.convert(point, from: nil))
            else {
                answer(["error": "nothing under the column there"])
                return
            }
            // Notches of 10 points, as a wheel sends them: down the list is
            // the wheel turned towards you, a negative delta.
            var left = dy
            func turn() {
                guard abs(left) > 0.5 else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { report() }
                    return
                }
                let step = left > 0 ? min(left, 10) : max(left, -10)
                left -= step
                if let cg = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 1,
                    wheel1: Int32(-step),
                    wheel2: 0,
                    wheel3: 0
                ) {
                    cg.location = CGPoint(
                        x: window.frame.minX + point.x,
                        y: (NSScreen.screens.first?.frame.height ?? 0) - (window.frame.minY + point.y)
                    )
                    if let event = NSEvent(cgEvent: cg) {
                        under.scrollWheel(with: event)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { turn() }
            }
            turn()

        case "place":
            // A tab put at another place in the row, as a drag would.
            guard let id = request["id"] as? String,
                  let to = request["to"] as? Int,
                  let tab = browser.tabs
                      .first(where: { Bench.short($0) == id && (Store.testing || $0.bench) && !$0.agent })
            else {
                answer(["error": "place needs a tab id and an index"])
                return
            }
            browser.move(tab, to: to)
            answer(["at": browser.tabs.firstIndex { $0.id == tab.id } ?? -1])

        case "group":
            // Tab groups, as their menus make and change them (TabGroups.swift):
            // a tab into a new group or an existing one, or out; a group
            // folded or opened. Test runs only: it rearranges your tabs.
            guard Store.testing else {
                answer(["error": "group only works on a --test run"])
                return
            }
            let named = request["name"] as? String ?? ""
            let group = browser.tabGroups
                .first {
                    $0.name == named || $0.id.uuidString.lowercased().hasPrefix(named.lowercased()) && !named.isEmpty
                }
            if let id = request["id"] as? String {
                guard let tab = browser.tabs.first(where: { Bench.short($0) == id })
                else {
                    answer(["error": "no tab “\(id)” — see tabs"])
                    return
                }
                if request["new"] as? Bool == true {
                    let made = browser.addTabGroup(containing: tab)
                    if !named.isEmpty {
                        browser.renameTabGroup(made, to: named)
                    }
                    browser.editingGroupID = nil
                } else if request["out"] as? Bool == true {
                    // Carried out of its group and let go in the row, as the
                    // strip's drop does it: before "before", or at the end.
                    let before = (request["before"] as? String)
                        .flatMap { id in browser.tabs.first { Bench.short($0) == id }?.id }
                    browser.move(tab, outOfGroupBefore: before)
                } else if named == "none" {
                    browser.move(tab, toGroup: nil)
                } else if let group {
                    browser.move(tab, toGroup: group.id)
                } else {
                    answer(["error": "no group “\(named)”"])
                    return
                }
            } else if let colour = request["colour"] as? Int {
                // Colour… from its menu: 0 is None.
                guard let group else {
                    answer(["error": "no group “\(named)”"])
                    return
                }
                browser.setTabGroupColour(group.id, to: colour)
            } else if request["fold"] as? Bool == true {
                guard let group else {
                    answer(["error": "no group “\(named)”"])
                    return
                }
                browser.toggleTabGroup(group.id)
            } else if request["newTab"] as? Bool == true {
                // New Tab in Group, from its heading's menu.
                guard let group else {
                    answer(["error": "no group “\(named)”"])
                    return
                }
                browser.newTab(inGroup: group.id)
            } else if request["close"] as? Bool == true {
                guard let group else {
                    answer(["error": "no group “\(named)”"])
                    return
                }
                browser.closeTabGroup(group.id)
            } else if let all = request["all"] as? String {
                // Fold All Groups / Unfold All Groups, from the View menu's
                // item or the space's menu ("via": "view" or "space"), or
                // straight; nothing is shown.
                let title = all == "fold" ? "Fold All Groups" : "Unfold All Groups"
                switch request["via"] as? String {
                case "view":
                    guard let view = NSApp.mainMenu?.items.first(where: { $0.title == "View" })?.submenu else {
                        answer(["error": "no View menu"])
                        return
                    }
                    view.delegate?.menuNeedsUpdate?(view)
                    view.update()
                    guard let at = view.items.firstIndex(where: { $0.title == title })
                    else {
                        answer(["error": "no “\(title)” in View"])
                        return
                    }
                    view.performActionForItem(at: at)
                case "space":
                    let menu = SpaceMenu.menu(for: browser)
                    guard let at = menu.items.firstIndex(where: { $0.title == title })
                    else {
                        answer(["error": "no “\(title)” in the space's menu"])
                        return
                    }
                    menu.performActionForItem(at: at)
                default:
                    browser.foldAllGroups(all == "fold")
                }
            }
            func items(_ menu: NSMenu?) -> [[String: Any]] {
                (menu?.items ?? []).filter { $0.title.hasSuffix("All Groups") }.map {
                    [
                        "title": $0.title,
                        "enabled": $0.isEnabled,
                        "key": $0.keyEquivalent,
                        "option": $0.keyEquivalentModifierMask.contains(.option),
                        "command": $0.keyEquivalentModifierMask.contains(.command),
                    ] as [String: Any]
                }
            }
            let view = NSApp.mainMenu?.items.first(where: { $0.title == "View" })?.submenu
            view?.delegate?.menuNeedsUpdate?(view!)
            view?.update()
            // ⌘[ and ⌘] as this keyboard types them, beside which the two sit.
            let tabsMenu = NSApp.mainMenu?.items.first(where: { $0.title == "Tabs" })?.submenu
            let brackets = ["Back", "Forward"]
                .map { title in tabsMenu?.items.first { $0.title == title }?.keyEquivalent ?? "" }
            answer([
                "viewItems": items(view),
                "spaceItems": items(SpaceMenu.menu(for: browser)),
                "brackets": brackets,
                "launching": browser.launching,
                "active": browser.active.map(Bench.short) ?? "",
                "on": browser.prefs.usesTabGroups,
                "groups": browser.tabGroups.map { group in
                    [
                        "id": String(group.id.uuidString.prefix(8)).lowercased(),
                        "name": group.name,
                        "collapsed": group.collapsed,
                        "colour": group.colour ?? 0,
                        "tabs": browser.tabs(in: group.id).map(Bench.short),
                    ] as [String: Any]
                },
            ])

        case "spreadGroups":
            // A space's groups as its panel draws them (Browser.spreadGroups),
            // an empty one too, which no file holds until a tab is in it.
            // "space", the space's place from 1.
            guard let index = request["space"] as? Int, browser.spaces.indices.contains(index - 1) else {
                answer(["error": "spreadGroups needs a space number"])
                return
            }
            answer(["groups": browser.spreadGroups(browser.spaces[index - 1].id).map {
                ["id": $0.id.uuidString, "name": $0.name, "collapsed": $0.collapsed] as [String: Any]
            }])

        case "tospace":
            // Move to Space from a tab's menu, to the Nth space. Test runs only.
            guard Store.testing else {
                answer(["error": "tospace only works on a --test run"])
                return
            }
            // "group": a group by name, as its menu's Move Group to Space.
            // "pinFolder": a pinned-rows folder by name, as its menu's Move
            // Folder to Space.
            if let name = request["pinFolder"] as? String,
               let index = request["index"] as? Int,
               browser.spaces.indices.contains(index - 1) {
                guard let folder = browser.pinFolders.first(where: { $0.name == name }) else {
                    answer(["error": "no folder “\(name)”"])
                    return
                }
                browser.move(pinFolder: folder.id, toSpace: browser.spaces[index - 1].id)
                answer([
                    "space": browser.spaces[index - 1].name,
                    "tabs": browser.tabs.map(Bench.short),
                    "folders": browser.pinFolders.map(\.name),
                ])
                return
            }
            if let name = request["group"] as? String,
               let index = request["index"] as? Int,
               browser.spaces.indices.contains(index - 1) {
                guard let group = browser.tabGroups.first(where: { $0.name == name }) else {
                    answer(["error": "no group “\(name)”"])
                    return
                }
                browser.move(group: group.id, toSpace: browser.spaces[index - 1].id)
                answer([
                    "space": browser.spaces[index - 1].name,
                    "tabs": browser.tabs.map(Bench.short),
                    "groups": browser.tabGroups.map(\.name),
                ])
                return
            }
            guard let id = request["id"] as? String,
                  let index = request["index"] as? Int,
                  let tab = browser.tabs.first(where: { Bench.short($0) == id }),
                  browser.spaces.indices.contains(index - 1)
            else {
                answer(["error": "tospace needs a tab id and a space number"])
                return
            }
            browser.move(tab, toSpace: browser.spaces[index - 1].id)
            answer(["space": browser.spaces[index - 1].name, "tabs": browser.tabs.map(Bench.short)])

        case "window":
            // The browser's window, when a probe started hidden came up
            // without one: the Window menu's own item for it.
            guard Store.testing else {
                answer(["error": "window only works on a --test run"])
                return
            }
            if (browser.window ?? Links.window)?.contentView != nil,
               NSApp.windows.contains(where: { $0 === (browser.window ?? Links.window) }) {
                answer(["window": "there"])
                return
            }
            let items = NSApp.mainMenu?.items.first { $0.submenu?.title == "Window" }?.submenu?.items ?? []
            guard let item = items.first(where: { $0.title == "Search" }), let action = item.action else {
                answer(["error": "no Search item in the Window menu", "items": items.map(\.title)])
                return
            }
            NSApp.sendAction(action, to: item.target, from: item)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                answer(["window": NSApp.windows.map { "\(type(of: $0))" }, "hidden": NSApp.isHidden])
            }

        case "pages":
            // Pages that WebKit will paint, for `picture`, from a probe started
            // hidden: the app shown again without coming forward, but only
            // once its windows are all off the screen — the browser's own put
            // away, the bench's room far off every screen. Anything of the
            // app's that would show on a screen and the app is hidden again.
            guard Store.testing,
                  let window = browser.window ?? Links.window
            else {
                answer(["error": "pages only works on a --test run"])
                return
            }
            func onScreen(_ w: NSWindow) -> Bool {
                NSScreen.screens.contains { $0.frame.intersects(w.frame) }
            }
            if request["on"] as? Bool == true {
                _ = room ?? makeRoom()
                window.orderOut(nil)
                for other in NSApp.windows where other !== room && onScreen(other) {
                    other.orderOut(nil)
                }
                Bench.pagesShown = true
                NSApp.unhideWithoutActivation()
                let showing = NSApp.windows.filter { $0.isVisible && onScreen($0) }
                if !showing.isEmpty {
                    NSApp.hide(nil)
                    answer(["error": "a window would have shown: \(showing.map { "\(type(of: $0))" })"])
                    return
                }
                answer(["pages": true])
            } else {
                NSApp.hide(nil)
                Bench.pagesShown = false
                window.orderFront(nil)
                answer(["pages": false])
            }

        case "picture":
            // The whole window as a picture — the app's own drawing, with each
            // page on screen put in as WebKit pictures it — from a probe
            // started hidden, so nothing shows on anybody's screen. For the
            // images on the site.
            guard Store.testing else {
                answer(["error": "picture only works on a --test run"])
                return
            }
            guard let window = browser.window ?? Links.window,
                  let frame = window.contentView?.superview,
                  let path = request["path"] as? String,
                  !path.isEmpty
            else {
                answer(["error": "picture needs a path"])
                return
            }
            func pages(in view: NSView) -> [WKWebView] {
                if let web = view as? WKWebView {
                    return [web]
                }
                return view.subviews.flatMap(pages)
            }
            // The page, when WebKit paints (see `pages`): the tab's address
            // loaded afresh in a view of its own in the bench's room, sized
            // as the page is, and pictured there.
            if !NSApp.isHidden,
               request["page"] as? Bool != false,
               let tab = browser.active,
               let address = tab.address,
               let live = tab.built,
               live.window === window {
                let rect = live.convert(live.bounds, to: nil)
                guard let chrome = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)
                else {
                    answer(["error": "nothing drawn"])
                    return
                }
                frame.cacheDisplay(in: frame.bounds, to: chrome)
                let stand = room ?? makeRoom()
                // The tab's own page by default — as it is, reader view or
                // things hidden included — lent to the room for the picture
                // and handed back; or, with `fresh`, the address loaded anew.
                let fresh = request["fresh"] as? Bool == true
                let home = live.superview
                let homeFrame = live.frame
                let page = fresh ? WKWebView(
                    frame: NSRect(origin: .zero, size: rect.size),
                    configuration: Web.configuration()
                ) : live
                if !fresh {
                    live.removeFromSuperview()
                    live.frame = NSRect(origin: .zero, size: rect.size)
                    live.alphaValue = 1
                }
                func giveBack() {
                    guard !fresh else {
                        page.removeFromSuperview()
                        return
                    }
                    live.removeFromSuperview()
                    live.frame = homeFrame
                    home?.addSubview(live)
                }
                // A window off every screen counts as covered, and WebKit
                // paints nothing it thinks nobody sees; this one is told to
                // paint regardless.
                let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
                if page.responds(to: occlusion) {
                    typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                    unsafeBitCast(page.method(for: occlusion), to: Setter.self)(page, occlusion, false)
                }
                stand.contentView?.addSubview(page)
                if fresh {
                    page.load(URLRequest(url: address))
                }
                let settle = request["settle"] as? Double ?? 3
                func whenLoaded(_ tries: Int) {
                    guard page.isLoading, tries > 0 else {
                        DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
                            page.takeSnapshot(with: nil) { image, _ in
                                MainActor.assumeIsolated {
                                    giveBack()
                                    let drawn = NSBitmapImageRep(
                                        bitmapDataPlanes: nil,
                                        pixelsWide: chrome.pixelsWide,
                                        pixelsHigh: chrome.pixelsHigh,
                                        bitsPerSample: 8,
                                        samplesPerPixel: 4,
                                        hasAlpha: true,
                                        isPlanar: false,
                                        colorSpaceName: .deviceRGB,
                                        bytesPerRow: 0,
                                        bitsPerPixel: 0
                                    )
                                    guard let drawn else {
                                        answer(["error": "nothing drawn"])
                                        return
                                    }
                                    drawn.size = frame.bounds.size
                                    NSGraphicsContext.saveGraphicsState()
                                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: drawn)
                                    chrome.draw(in: frame.bounds)
                                    image?.draw(in: rect)
                                    NSGraphicsContext.restoreGraphicsState()
                                    do {
                                        try drawn.representation(using: .png, properties: [:])?
                                            .write(to: URL(fileURLWithPath: path))
                                        answer([
                                            "saved": path,
                                            "pixels": [drawn.pixelsWide, drawn.pixelsHigh],
                                            "page": [
                                                Int(rect.minX),
                                                Int(frame.bounds.height - rect.maxY),
                                                Int(rect.width),
                                                Int(rect.height),
                                            ],
                                            "points": [Int(frame.bounds.width), Int(frame.bounds.height)],
                                            "lights": Bench.lights(of: window),
                                        ])
                                    } catch {
                                        answer(["error": error.localizedDescription])
                                    }
                                }
                            }
                        }
                        return
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { whenLoaded(tries - 1) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { whenLoaded(80) }
                return
            }
            let shown = pages(in: frame).filter { !$0.isHidden && $0.alphaValue > 0 && !$0.frame.isEmpty }
            var taken: [(WKWebView, NSImage)] = []
            var left = shown.count
            func draw() {
                // Each page's picture where the page is, the page itself put
                // aside for the one drawing.
                var covers: [NSImageView] = []
                for (web, image) in taken {
                    let cover = NSImageView(frame: web.frame)
                    cover.image = image
                    cover.imageScaling = .scaleAxesIndependently
                    cover.autoresizingMask = web.autoresizingMask
                    web.superview?.addSubview(cover, positioned: .above, relativeTo: web)
                    web.isHidden = true
                    covers.append(cover)
                }
                frame.layoutSubtreeIfNeeded()
                defer {
                    covers.forEach { $0.removeFromSuperview() }
                    taken.forEach { $0.0.isHidden = false }
                }
                guard let picture = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else {
                    answer(["error": "nothing drawn"])
                    return
                }
                frame.cacheDisplay(in: frame.bounds, to: picture)
                do {
                    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    answer([
                        "saved": path,
                        "pixels": [picture.pixelsWide, picture.pixelsHigh],
                        "points": [Int(frame.bounds.width), Int(frame.bounds.height)],
                        "lights": Bench.lights(of: window),
                    ])
                } catch {
                    answer(["error": error.localizedDescription])
                }
            }
            guard left > 0 else {
                draw()
                return
            }
            for web in shown {
                web.takeSnapshot(with: nil) { image, _ in
                    MainActor.assumeIsolated {
                        if let image {
                            taken.append((web, image))
                        }
                        left -= 1
                        if left == 0 {
                            draw()
                        }
                    }
                }
            }

        case "seam":
            // The browser's window told it is in full screen ("fullScreen")
            // or in sight ("visible", with the occlusion notification macOS
            // would post), without AppKit doing either (BenchSeams), and
            // Search left for another app and come back to ("app": "left" or
            // "back"), as its notifications say. "real" undoes the telling.
            // Answers what the window says, the Escapes and full-screen asks
            // that reached it, and the floating video. Hidden test runs only.
            guard Store.testing, NSApp.isHidden else {
                answer(["error": "seam is for hidden test runs"])
                return
            }
            guard let window = browser.window else {
                answer(["error": "seam needs the browser's window"])
                return
            }
            if request["real"] as? Bool == true {
                BenchSeams.fullScreen = nil
                BenchSeams.visible = nil
                BenchSeams.restore(window)
            }
            if request["fullScreen"] is Bool || request["visible"] is Bool || request["count"] is Bool
                || request["minimized"] is Bool {
                BenchSeams.fake(window)
            }
            if let on = request["minimized"] as? Bool {
                BenchSeams.minimized = on
            }
            if request["real"] as? Bool == true {
                BenchSeams.minimized = nil
            }
            if let on = request["fullScreen"] as? Bool {
                BenchSeams.fullScreen = on
            }
            if request["count"] as? Bool == true {
                BenchSeams.escapes = 0
                BenchSeams.toggles = 0
            }
            if let on = request["visible"] as? Bool {
                BenchSeams.visible = on
                NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            // "reopen": the Dock icon clicked, AppKit saying whether any
            // window of the app is shown (its value: the floating video's,
            // a download's): whether a browser window is brought. Only asked:
            // a hidden probe's windows are never ordered in.
            var reopens: Bool?
            if let anyShown = request["reopen"] as? Bool {
                reopens = Browsers.reopening(anyShown: anyShown)
            }
            switch request["app"] as? String {
            case "left":
                // The little window off every screen; the page taken for a
                // player's, and drawn as if seen, so its video plays on.
                Float.benchAway = NSPoint(x: -20000, y: -20000)
                if let tab = browser.active {
                    if let host = tab.address?.host() {
                        Players.benchHosts.insert(host)
                    }
                    let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
                    if tab.web.responds(to: occlusion) {
                        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                        unsafeBitCast(tab.web.method(for: occlusion), to: Setter.self)(tab.web, occlusion, false)
                    }
                }
                browser.appLeft()
            case "back":
                browser.appBack()
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (request["wait"] as? Double ?? 0.3)) {
                answer([
                    "fullScreen": window.styleMask.contains(.fullScreen),
                    "visible": window.occlusionState.contains(.visible),
                    "escapes": BenchSeams.escapes,
                    "toggles": BenchSeams.toggles,
                    "showing": browser.floater.showing,
                    "floating": browser.floating?.uuidString ?? "",
                    "playing": browser.active?.playingVideo ?? false,
                    "reopens": reopens.map { $0 as Any } ?? NSNull(),
                    "minimized": window.isMiniaturized,
                    // Every window the app has, as AppKit's Dock click,
                    // ⌘` and the Window menu judge them.
                    "windows": NSApp.windows.map { w -> [String: Any] in
                        [
                            "class": "\(type(of: w))",
                            "visible": w.isVisible,
                            "key": w.canBecomeKey,
                            "main": w.canBecomeMain,
                            "menu": !w.isExcludedFromWindowsMenu,
                            "behavior": w.collectionBehavior.rawValue,
                            "level": w.level.rawValue,
                            "mini": w.isMiniaturized,
                            "browser": Browsers.browser(for: w) != nil,
                            "frame": [w.frame.minX, w.frame.minY, w.frame.width, w.frame.height],
                            "alpha": w.alphaValue,
                        ]
                    },
                ])
            }

        case "meetpip":
            // Google Meet's own little window (MeetPiP.swift), in a test run
            // only, where it is made but never shown. "state": the windows
            // open and which tabs gave mediaSession Chrome's handler. "eval"
            // (js, n): in the Nth window's page. "tap" (selector, n): a real
            // click there. "close" (n): its close button, as a hand's.
            guard Store.testing else {
                answer(["error": "meetpip only works on a --test run"])
                return
            }
            let windows = MeetPiPWindow.all
            let n = request["n"] as? Int ?? 0
            switch request["action"] as? String ?? "state" {
            case "eval":
                guard windows.indices.contains(n),
                      let js = request["js"] as? String
                else {
                    answer(["error": "no window \(n)"])
                    return
                }
                windows[n].web.evaluateJavaScript(js) { value, error in
                    MainActor.assumeIsolated {
                        if let error {
                            answer(["error": error.localizedDescription])
                            return
                        }
                        answer(["value": Bench.plain(value)])
                    }
                }
            case "tap":
                guard windows.indices.contains(n),
                      let selector = request["selector"] as? String
                else {
                    answer(["error": "no window \(n)"])
                    return
                }
                let view = windows[n].web
                view.evaluateJavaScript(Bench.locate(selector)) { value, error in
                    MainActor.assumeIsolated {
                        guard let point = value as? [Double], point.count == 2, view.window != nil else {
                            answer(["error": error?.localizedDescription ?? "nothing matches \(selector)"])
                            return
                        }
                        PageHands.click(view, at: point)
                        answer(["ok": true])
                    }
                }
            case "close":
                guard windows.indices.contains(n) else {
                    answer(["error": "no window \(n)"])
                    return
                }
                windows[n].panel.performClose(nil)
                answer(["open": MeetPiPWindow.all.count])
            case "shot":
                // A PNG of the Nth window's page, drawn off screen as `shot`
                // draws a tab's: the panel stays where it is, never shown.
                guard windows.indices.contains(n) else {
                    answer(["error": "no window \(n)"])
                    return
                }
                let path = (request["path"] as? String) ?? NSTemporaryDirectory() + "search-bench-meetpip-\(n).png"
                shoot(windows[n].web, to: URL(fileURLWithPath: path), width: request["width"] as? Double, answer)
            default:
                answer([
                    "on": MeetPiP.on,
                    "windows": windows.map(\.state),
                    "active": browser.active.map { Bench.short($0) } ?? "",
                    "armed": (browser.tabs + browser.parkedTabs).filter(\.meetPiPArmed).map(\.id.uuidString),
                    "visibleOnScreen": windows.contains { $0.panel.isVisible },
                ])
            }

        case "cross":
            // A tab's cross clicked across the top, as a hand clicks it. The
            // window hands the press and the release to the cross, and lets
            // the tab's own gestures under it hear them too: its press, which
            // brings a tab forward as the button goes down (TabPress), and
            // its click, on the way up (OneClick). A hidden probe's window
            // hands a made event to no view, so both are given here, each
            // asked first, as the tab's gestures ask, whether the click is a
            // cross's (CloseClick.holds). "unguarded": true leaves the
            // asking out, as before #1783: the tab came forward, then closed.
            // The pointer is never over a hidden tab, so the cross is shown
            // as though it were. Which tabs were on screen meanwhile comes
            // back, and whether a video floated.
            guard Store.testing else {
                answer(["error": "cross only works on a --test run"])
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            guard let window = browser.window,
                  let root = window.contentView?.superview
            else {
                answer(["error": "no window"])
                return
            }
            root.layoutSubtreeIfNeeded()
            func cross(in view: NSView) -> CloseClick.Cross? {
                if let found = view as? CloseClick.Cross, found.tab == tab.id {
                    return found
                }
                for sub in view.subviews {
                    if let found = cross(in: sub) {
                        return found
                    }
                }
                return nil
            }
            guard let target = cross(in: root) else {
                answer(["error": "no cross for that tab across the top"])
                return
            }
            target.armed = true
            let guarded = request["unguarded"] as? Bool != true
            let point = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(
                    with: type,
                    location: point,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 1,
                    pressure: type == .leftMouseUp ? 0 : 1
                )
            }
            var seen: [String] = []
            let watch = browser.$activeID.sink { id in
                if let id,
                   let short = browser.tabs.first(where: { $0.id == id }).map(Bench.short) {
                    seen.append(short)
                }
            }
            let before = browser.tabs.count
            var heard: [String] = []
            CloseClick.pressed()
            guard let down = event(.leftMouseDown) else {
                answer(["error": "no event"])
                return
            }
            target.mouseDown(with: down)
            // The tab's press.
            if !guarded || !CloseClick.holds(down) {
                heard.append("press")
                browser.clearTabSelection()
                browser.select(tab)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                guard let up = event(.leftMouseUp) else {
                    return
                }
                target.mouseUp(with: up)
                // The tab's click, which the press made the live one.
                if !guarded || !CloseClick.holds(up) {
                    heard.append("click")
                    if browser.tabs.contains(where: { $0.id == tab.id }),
                       browser.activeID != tab.id {
                        browser.select(tab)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + (request["wait"] as? Double ?? 1.5)) {
                    watch.cancel()
                    answer([
                        "closed": !browser.tabs.contains { $0.id == tab.id },
                        "tabsBefore": before,
                        "tabsAfter": browser.tabs.count,
                        "heard": heard,
                        "active": browser.active.map(Bench.short) ?? "",
                        "seen": seen,
                        "showing": browser.floater.showing,
                        "floating": browser.tabs.first { $0.id == browser.floating }.map(Bench.short) ?? "",
                        "later": CloseClick.holds(nil, now: ProcessInfo.processInfo.systemUptime),
                    ])
                }
            }

        case "float":
            // The floating window's gestures, handed to it as a trackpad, a
            // wheel or a click would, on screens made up far off the real
            // ones: where a flick, a pull at a side, a dock and a click on
            // the sliver leave it. Test runs only, with the window off every
            // screen (after `film float`, or `float` with action `up`), and
            // nothing shown.
            guard Store.testing else {
                answer(["error": "float only works on a --test run"])
                return
            }
            // Whether the little window is up, and whose video it holds.
            if request["action"] as? String == "showing" {
                answer(["showing": browser.floater.showing, "floating": browser.floating?.uuidString ?? ""])
                return
            }
            if request["action"] as? String == "up" {
                // The window itself, off every screen, with no video to find:
                // the button and the size are what is under test.
                Float.benchAway = NSPoint(x: -20000, y: -20000)
                browser.floater.lift(NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 247)))
                answer(["showing": browser.floater.showing])
                return
            }
            // Over to another tab (`to`), as ⌃Tab goes, with Float the video
            // on its own deciding whether the active tab's video comes along
            // (idea 1248). Unlike `film float` via "switch", the page is not
            // taken for a player's: the real site's own answer is under test.
            if request["action"] as? String == "leave" {
                guard let to = find(["id": request["to"] as Any], in: browser)
                else {
                    answer(["error": "float leave needs `to`, another tab"])
                    return
                }
                Float.benchAway = NSPoint(x: -20000, y: -20000)
                if let tab = browser.active {
                    let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
                    if tab.web.responds(to: occlusion) {
                        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                        unsafeBitCast(tab.web.method(for: occlusion), to: Setter.self)(tab.web, occlusion, false)
                    }
                }
                let playing = browser.active?.playingVideo ?? false
                browser.select(to)
                DispatchQueue.main.asyncAfter(deadline: .now() + (request["wait"] as? Double ?? 1.5)) {
                    answer([
                        "showing": browser.floater.showing,
                        "playing": playing,
                        "floating": browser.tabs.first { $0.id == browser.floating }.map(Bench.short) ?? "",
                    ])
                }
                return
            }
            // The active tab's video out, as ⇧⌘P lifts it, into the little
            // window off every screen.
            if request["action"] as? String == "lift" {
                Float.benchAway = NSPoint(x: -20000, y: -20000)
                if let tab = browser.active {
                    let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
                    if tab.web.responds(to: occlusion) {
                        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                        unsafeBitCast(tab.web.method(for: occlusion), to: Setter.self)(tab.web, occlusion, false)
                    }
                }
                browser.toggleFloat()
                DispatchQueue.main.asyncAfter(deadline: .now() + (request["wait"] as? Double ?? 1)) {
                    answer([
                        "showing": browser.floater.showing,
                        "floating": browser.tabs.first { $0.id == browser.floating }.map(Bench.short) ?? "",
                        "window": Browsers.all.firstIndex { $0 === browser }.map { $0 + 1 } ?? 0,
                    ])
                }
                return
            }
            // The return button, pressed (idea 1177): which window it brings
            // forward, and that it makes none. In a test run nothing is ordered
            // in; the window it would bring is told instead.
            if request["action"] as? String == "return" {
                let owner = Browsers.all.first { $0.floating != nil }
                let made = Browsers.all.count, numbers = Set(NSApp.windows.map(\.windowNumber))
                // What the button brought forward before the fix: the app's first window.
                let first = NSApp.windows.first { $0.contentView != nil }
                let firstKind = first
                    .map { w in
                        Browsers.browser(for: w) === owner ? "owner" : Browsers
                            .browser(for: w) != nil ? "other browser" : "\(type(of: w))"
                    } ?? "none"
                browser.floater.onReturn?()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    let to = Browser.returnedTo
                    answer([
                        "showing": browser.floater.showing,
                        "floating": Browsers.all.contains { $0.floating != nil },
                        "owner": owner.flatMap { o in Browsers.all.firstIndex { $0 === o }.map { $0 + 1 } } ?? 0,
                        "to": to.flatMap { t in Browsers.all.firstIndex { $0 === t }.map { $0 + 1 } } ?? 0,
                        "active": (to ?? owner)?.active.map(Bench.short) ?? "",
                        "space": (to ?? owner)?.space.name ?? "",
                        "firstWindow": firstKind,
                        "browsersMade": Browsers.all.count - made,
                        "windowsMade": NSApp.windows.filter { !numbers.contains($0.windowNumber) && $0.isVisible }
                            .count,
                        "onScreen": NSApp.windows
                            .filter { w in
                                w.isVisible && w.alphaValue > 0 && NSScreen.screens
                                    .contains { $0.frame.intersects(w.frame) }
                            }
                            .count,
                    ])
                }
                return
            }
            guard Float.benchAway != nil,
                  let panel = NSApp.windows.first(where: { "\(type(of: $0))" == "Panel" && $0.isVisible }),
                  let controls = panel.contentView?.subviews.first(where: { "\(type(of: $0))" == "Controls" })
            else {
                answer(["error": "float needs the floating window up, off screen (film float first)"])
                return
            }
            let screen = NSRect(x: -30000, y: -30000, width: 1440, height: 900)
            if Float.benchScreens == nil {
                Float.benchScreens = [screen]
            }
            func state() -> [String: Any] {
                let f = panel.frame
                let first = Float.benchScreens?.first ?? screen
                let made: [[Int]] = (Float.benchScreens ?? []).map { made in
                    [Int(made.minX - first.minX), Int(made.minY - first.minY), Int(made.width), Int(made.height)]
                }
                let x = Int((f.minX - first.minX).rounded()), y = Int((f.minY - first.minY).rounded())
                let shown = Int((f.intersection(first).width / f.width * 100).rounded())
                let buttons = controls.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }.count
                return [
                    "x": x,
                    "y": y,
                    "width": Int(f.width),
                    "height": Int(f.height),
                    "screens": made,
                    "shown": shown,
                    "buttons": buttons,
                ]
            }
            // Where it goes on its way, every few milliseconds for a second
            // and a bit: how far out it swings, and where it comes to rest.
            func follow(_ done: @escaping ([String: Any]) -> Void) {
                let first = Float.benchScreens?.first ?? screen
                var xs: [Int] = []
                func look(_ left: Int) {
                    xs.append(Int((panel.frame.minX - first.minX).rounded()))
                    guard left > 0 else {
                        var out = state()
                        out["path"] = xs.enumerated().filter { $0.offset % 4 == 0 }.map(\.element)
                        out["least"] = xs.min() ?? 0
                        out["most"] = xs.max() ?? 0
                        done(out)
                        return
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { look(left - 1) }
                }
                look(130)
            }
            // A scroll event whose fingers went `way` on screen, as the
            // window reads it, whatever the Mac's scrolling direction.
            func scroll(_ way: CGVector, phase: Int64, continuous: Bool) -> NSEvent? {
                func make(_ dx: Double, _ dy: Double) -> NSEvent? {
                    guard let cg = CGEvent(
                        scrollWheelEvent2Source: nil,
                        units: continuous ? .pixel : .line,
                        wheelCount: 2,
                        wheel1: 0,
                        wheel2: 0,
                        wheel3: 0
                    )
                    else {
                        return nil
                    }
                    cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
                    if continuous {
                        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
                        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
                    } else {
                        cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(dy))
                        cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(dx))
                    }
                    cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                    return NSEvent(cgEvent: cg)
                }
                guard let probe = make(1, 1) else {
                    return nil
                }
                let sign: CGFloat = probe.isDirectionInvertedFromDevice ? 1 : -1
                let perX = sign * probe.scrollingDeltaX, perY = -sign * probe.scrollingDeltaY
                guard perX != 0, perY != 0 else {
                    return nil
                }
                return make(Double(way.dx / perX), Double(way.dy / perY))
            }
            let args = request["args"] as? [Double] ?? []
            switch request["action"] as? String {
            case "screens":
                // One made-up screen, or two side by side.
                Float.benchScreens = request["two"] as? Bool == true
                    ? [screen, screen.offsetBy(dx: screen.width, dy: 0)] : [screen]
                answer(state())
            case "place":
                guard args.count == 2 else {
                    answer(["error": "float place X Y"])
                    return
                }
                let first = Float.benchScreens?.first ?? screen
                panel.setFrameOrigin(NSPoint(x: first.minX + args[0], y: first.minY + args[1]))
                answer(state())
            case "swipe":
                // Fingers down, DX, DY on screen in STEPS moves MS apart, up.
                guard args.count >= 2 else {
                    answer(["error": "float swipe DX DY [STEPS] [MS]"])
                    return
                }
                let steps = max(1, Int(args.count > 2 ? args[2] : 10))
                let gap = (args.count > 3 ? args[3] : 16) / 1000
                let step = CGVector(dx: args[0] / Double(steps), dy: args[1] / Double(steps))
                if let down = scroll(.zero, phase: 1, continuous: true) {
                    controls.scrollWheel(with: down)
                }
                func move(_ n: Int) {
                    guard n < steps else {
                        if let up = scroll(.zero, phase: 4, continuous: true) {
                            controls.scrollWheel(with: up)
                        }
                        follow { answer($0) }
                        return
                    }
                    if let e = scroll(step, phase: 2, continuous: true) {
                        controls.scrollWheel(with: e)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + gap) { move(n + 1) }
                }
                move(0)
            case "wheel":
                guard args.count == 2, let e = scroll(CGVector(dx: args[0], dy: args[1]), phase: 0, continuous: false)
                else {
                    answer(["error": "float wheel DX DY"])
                    return
                }
                controls.scrollWheel(with: e)
                follow { answer($0) }
            case "offer":
                Float.minimizes = request["on"] as? Bool ?? true
                answer(state())
            case "minimize":
                Float.shown?.benchTuck()
                follow { answer($0) }
            case "click":
                let middle = NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard let e = NSEvent.mouseEvent(
                        with: type,
                        location: middle,
                        modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: panel.windowNumber,
                        context: nil,
                        eventNumber: 0,
                        clickCount: 1,
                        pressure: type == .leftMouseUp ? 0 : 1
                    ) else {
                        continue
                    }
                    if type == .leftMouseDown {
                        controls.mouseDown(with: e)
                    } else {
                        controls.mouseUp(with: e)
                    }
                }
                follow { answer($0) }
            default:
                answer(state())
            }

        case "rate":
            // How often the tab on screen gets an animation frame: its
            // requestAnimationFrame callbacks counted for a second or two.
            // A hidden app draws nothing, so the tab's stage is lent to the
            // borderless window off every screen, as `film float` does, with
            // WebKit told not to count it as covered; then it goes back. The
            // probe stays hidden throughout. Only from a probe started hidden.
            guard Store.testing else {
                answer(["error": "rate only works on a --test run"])
                return
            }
            guard NSApp.isHidden else {
                answer(["error": "rate needs a probe started hidden"])
                return
            }
            guard let window = browser.window ?? Links.window, let tab = browser.active, let web = tab.built
            else {
                answer(["error": "rate needs a tab on screen with a page"])
                return
            }
            func stages(in view: NSView) -> [StageView] {
                (view as? StageView).map { [$0] } ?? view.subviews.flatMap(stages)
            }
            guard let root = window.contentView,
                  let stage = stages(in: root).filter({ !$0.isHiddenOrHasHiddenAncestor })
                      .max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }),
                  let home = stage.superview
            else {
                answer(["error": "no stage in the window"])
                return
            }
            let seconds = min(4, max(0.5, request["seconds"] as? Double ?? 2))
            let hall = self.hall ?? {
                let hall = NSWindow(
                    contentRect: NSRect(x: -20000, y: -22000, width: 100, height: 100),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                hall.isReleasedWhenClosed = false
                hall.isExcludedFromWindowsMenu = true
                hall.collectionBehavior = [.transient, .ignoresCycle, .stationary]
                hall.hasShadow = false
                hall.canHide = false
                self.hall = hall
                return hall
            }()
            hall.setFrame(
                NSRect(x: -20000, y: -22000, width: stage.frame.width, height: stage.frame.height),
                display: false
            )
            hall.orderBack(nil)
            let place = stage.frame
            let after = home.subviews.firstIndex(of: stage)
                .flatMap { home.subviews.indices.contains($0 + 1) ? home.subviews[$0 + 1] : nil }
            stage.removeFromSuperview()
            stage.frame = NSRect(origin: .zero, size: place.size)
            hall.contentView?.addSubview(stage)
            let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            if web.responds(to: occlusion) {
                unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, false)
            }
            func giveBack() {
                if web.responds(to: occlusion) {
                    unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, true)
                }
                stage.removeFromSuperview()
                stage.frame = place
                if let after, after.superview === home {
                    home.addSubview(stage, positioned: .below, relativeTo: after)
                } else {
                    home.addSubview(stage)
                }
                hall.orderOut(nil)
            }
            // Half a second to settle in the window, then counted.
            let count = """
            return await new Promise(function (done) {
              var times = [], t0 = 0;
              function frame(t) {
                if (!t0) t0 = t;
                times.push(t);
                if (t - t0 < \(Int(seconds * 1000))) requestAnimationFrame(frame);
                else done({ frames: times.length - 1, ms: t - t0, visible: document.visibilityState,
                            gaps: times.slice(1).map(function (x, i) { return Math.round((x - times[i]) * 10) / 10; }) });
              }
              setTimeout(function () { requestAnimationFrame(frame); }, 500);
              setTimeout(function () { done({ frames: times.length ? times.length - 1 : 0, ms: times.length ? times[times.length - 1] - times[0] : 0,
                                              visible: document.visibilityState, gaps: [], timedOut: true }); }, \(Int(seconds * 1000) + 3000));
            });
            """
            web.callAsyncJavaScript(count, arguments: [:], in: nil, in: .page) { result in
                MainActor.assumeIsolated {
                    giveBack()
                    guard case .success(let value) = result, let found = value as? [String: Any] else {
                        if case .failure(let error) = result {
                            answer(["error": error.localizedDescription])
                        } else {
                            answer(["error": "no answer from the page"])
                        }
                        return
                    }
                    let frames = (found["frames"] as? NSNumber)?.doubleValue ?? 0
                    let ms = (found["ms"] as? NSNumber)?.doubleValue ?? 0
                    let gaps = (found["gaps"] as? [NSNumber] ?? []).map(\.doubleValue).sorted()
                    answer([
                        "fps": ms > 0 ? (frames / ms * 10000).rounded() / 10 : 0,
                        "medianGap": gaps.isEmpty ? 0 : gaps[gaps.count / 2],
                        "frames": Int(frames),
                        "visible": found["visible"] as? String ?? "",
                        "timedOut": found["timedOut"] as? Bool ?? false,
                        "screenHz": window.screen?.maximumFramesPerSecond ?? NSScreen.main?
                            .maximumFramesPerSecond ?? 0,
                        "url": web.url?.absoluteString ?? "",
                    ])
                }
            }

        case "animating":
            // What in the window keeps animating while nothing else moves:
            // every layer carrying a Core Animation animation, and whether
            // it is shown — none of it, nor any layer over it, hidden or
            // wholly transparent — and runs for ever, as a loading tab's
            // ring does. A shown one draws the window again at every frame
            // for as long as it runs (idea 847). Test runs only.
            guard Store.testing else {
                answer(["error": "animating only works on a --test run"])
                return
            }
            guard let root = (browser.window ?? Links.window)?.contentView?.superview?.layer
            else {
                answer(["error": "no window"])
                return
            }
            var found: [[String: Any]] = []
            func walk(_ layer: CALayer, shown: Bool) {
                let shown = shown && !layer.isHidden && layer.opacity > 0
                if let keys = layer.animationKeys(), !keys.isEmpty {
                    let forever = keys.contains { key in
                        guard let animation = layer.animation(forKey: key) else {
                            return false
                        }
                        return animation.repeatCount > 1e6 || animation.repeatDuration > 1e6 || animation.duration > 1e6
                    }
                    let place = layer.convert(layer.bounds, to: root)
                    found.append([
                        "keys": keys,
                        "shown": shown,
                        "forever": forever,
                        "x": Int(place.minX),
                        "y": Int(place.minY),
                        "width": Int(place.width),
                        "height": Int(place.height),
                    ])
                }
                for sublayer in layer.sublayers ?? [] {
                    walk(sublayer, shown: shown)
                }
            }
            walk(root, shown: true)
            answer([
                "animations": found,
                "shownForever": found.filter { $0["shown"] as? Bool == true && $0["forever"] as? Bool == true }
                    .count,
            ])

        case "film" where ["float", "land"].contains(request["action"] as? String ?? ""):
            // The video going out into its floating window, or back into its
            // tab (#257), recorded by the page itself on every frame it
            // draws: the size it is laid out at, the video's box in it, and
            // whether everything else is out of the way. Beside it, how much
            // of the view it is in the video fills.
            //
            // Only from a probe started hidden, and it stays hidden. The
            // little window opens off every screen, and the tab's stage is
            // lent to a borderless window off every screen for the filming;
            // those two are left out of the hiding, so WebKit draws the page
            // in them as it would for a person. (Showing the app instead,
            // with the browser's window moved off the screens, put that
            // window back on one: a titled window is put on a screen as it
            // is shown.)
            guard Store.testing else {
                answer(["error": "film only works on a --test run"])
                return
            }
            guard NSApp.isHidden else {
                answer(["error": "film float needs a probe started hidden"])
                return
            }
            guard let window = Links.window, let path = request["path"] as? String, !path.isEmpty
            else {
                answer(["error": "film float needs the browser's window (bench window) and a path"])
                return
            }
            let out = request["action"] as? String == "float"
            let floated = browser.floating.flatMap { id in browser.tabs.first { $0.id == id } }
            guard let tab = out ? browser.active : floated, out != browser.floater.showing
            else {
                answer(["error": out ? "already floating, or no tab" : "nothing is floating"])
                return
            }
            // How it goes: ⇧⌘P (the default), going to another tab and back
            // ("switch", Settings › Float the video when you switch tabs), or
            // another app coming forward and Search again ("app"). A page the
            // bench serves itself is taken for a player's, for those two.
            let via = request["via"] as? String ?? "key"
            let other = browser.tabs.first { $0.id != tab.id && !$0.isBlank && !$0.asleep }
            if via == "switch", out, other == nil {
                answer(["error": "film float via switch needs another tab"])
                return
            }
            if via != "key", let host = tab.address?.host() {
                Players.benchHosts.insert(host)
            }
            func stages(in view: NSView) -> [StageView] {
                (view as? StageView).map { [$0] } ?? view.subviews.flatMap(stages)
            }
            guard let root = window.contentView,
                  let stage = stages(in: root).filter({ !$0.isHiddenOrHasHiddenAncestor })
                      .max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }),
                  let home = stage.superview
            else {
                answer(["error": "no stage in the window"])
                return
            }
            let seconds = min(4, max(0.1, request["seconds"] as? Double ?? 1))
            Float.benchAway = NSPoint(x: -20000, y: -20000)
            let hall = self.hall ?? {
                let hall = NSWindow(
                    contentRect: NSRect(x: -20000, y: -22000, width: 100, height: 100),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                hall.isReleasedWhenClosed = false
                hall.isExcludedFromWindowsMenu = true
                hall.collectionBehavior = [.transient, .ignoresCycle, .stationary]
                hall.hasShadow = false
                // Left out of the hiding. It also keeps AppKit from taking
                // the little window, closing, for the last one and quitting.
                hall.canHide = false
                self.hall = hall
                return hall
            }()
            hall.setFrame(
                NSRect(x: -20000, y: -22000, width: stage.frame.width, height: stage.frame.height),
                display: false
            )
            hall.orderBack(nil)
            let place = stage.frame
            let after = home.subviews.firstIndex(of: stage)
                .flatMap { home.subviews.indices.contains($0 + 1) ? home.subviews[$0 + 1] : nil }
            stage.removeFromSuperview()
            stage.frame = NSRect(origin: .zero, size: place.size)
            hall.contentView?.addSubview(stage)
            func giveBack() {
                stage.removeFromSuperview()
                stage.frame = place
                if let after, after.superview === home {
                    home.addSubview(stage, positioned: .below, relativeTo: after)
                } else {
                    home.addSubview(stage)
                }
            }
            // A window off every screen counts as covered, and WebKit draws
            // nothing it thinks nobody sees.
            let web = tab.web
            let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            if web.responds(to: occlusion) {
                typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, false)
            }
            let record = """
            (function () {
              var log = window.__benchFilm = [], t0 = performance.now();
              window.__benchWall = Date.now();
              function look() {
                var v = document.querySelector('[data-office-float]');
                if (!v) {
                  var all = document.querySelectorAll('video'), most = -1;
                  for (var i = 0; i < all.length; i++) {
                    var b = all[i].getBoundingClientRect();
                    if (b.width * b.height > most) { most = b.width * b.height; v = all[i]; }
                  }
                }
                var on = document.documentElement.classList.contains('office-floating') ? 1 : 0;
                var r = v ? v.getBoundingClientRect() : { left: 0, top: 0, width: 0, height: 0 };
                log.push([Math.round(performance.now() - t0), innerWidth, innerHeight, r.left, r.top, r.width, r.height,
                          v ? v.videoWidth : 0, v ? v.videoHeight : 0, on,
                          v && !v.paused ? 1 : 0, document.visibilityState === 'visible' ? 1 : 0]);
              }
              // And each time the float's class comes or goes, the size the
              // page had then.
              var turns = window.__benchTurns = [];
              new MutationObserver(function () {
                var on = document.documentElement.classList.contains('office-floating') ? 1 : 0;
                if (!turns.length || turns[turns.length - 1][3] !== on)
                  turns.push([Math.round(performance.now() - t0), innerWidth, innerHeight, on]);
              }).observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
              // Looked at just after each frame is drawn, whatever order the
              // frame's own callbacks — a landing's among them — ran in.
              var drawn = new MessageChannel();
              drawn.port1.onmessage = function () {
                look();
                if (performance.now() - t0 < \(Int(seconds * 1000))) requestAnimationFrame(frame);
              };
              function frame() { drawn.port2.postMessage(0); }
              requestAnimationFrame(frame);
              return true;
            })();
            """
            // Where the page is, from this side, every few hundredths, and
            // what covers it meanwhile: the still over the little window,
            // the picture of the page over its tab.
            var hosts: [[String: Any]] = []
            var started = CACurrentMediaTime()
            var startedWall = Date().timeIntervalSince1970
            // Every size the web view is given on the way, however briefly:
            // each one is a layout WebKit is asked for.
            var sizes: [[Int]] = []
            web.postsFrameChangedNotifications = true
            let resized = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: web,
                queue: nil
            ) { _ in
                MainActor.assumeIsolated {
                    let size = web.frame.size
                    if sizes.last.map({ $0[1] != Int(size.width) || $0[2] != Int(size.height) }) ?? true {
                        sizes.append([Int((CACurrentMediaTime() - started) * 1000), Int(size.width), Int(size.height)])
                    }
                }
            }
            // What WebKit has handed this side to show, as against what the
            // page has laid out: the size of the page's frame in the layers
            // it last sent, and of the video's own layer in them. And the
            // picture itself: drawn by another of WebKit's processes into a
            // layer of its own (`host`, its size, and whether it is shown at
            // that size or stretched to another) inside the one it has been
            // given room in (`room`). The two disagree while that process has
            // still to draw at the new size.
            func drawn() -> [String: Any] {
                var frame: CGSize?, video: CGSize?, host: [Int] = [], room: [Int] = []
                func walk(_ layer: CALayer) {
                    let name = layer.name ?? ""
                    if frame == nil, name == "frame clipping" {
                        frame = layer.bounds.size
                    }
                    if host.isEmpty,
                       "\(type(of: layer))" == "CALayerHost",
                       let player = layer.superlayer,
                       "\(type(of: player))" == "WebAVPlayerLayer" {
                        host = [
                            Int(layer.bounds.width),
                            Int(layer.bounds.height),
                            CATransform3DIsIdentity(layer.transform) ? 1 : 0,
                        ]
                        room = [Int(player.bounds.width), Int(player.bounds.height)]
                    }
                    if name.contains(" VIDEO "),
                       layer.bounds.width * layer.bounds.height > (video.map { $0.width * $0.height } ?? -1) {
                        video = layer.bounds.size
                    }
                    layer.sublayers?.forEach(walk)
                }
                if let root = web.layer {
                    walk(root)
                }
                return [
                    "page": frame.map { [Int($0.width), Int($0.height)] } ?? [],
                    "video": video.map { [Int($0.width), Int($0.height)] } ?? [],
                    "host": host,
                    "room": room,
                ]
            }
            // Each time round the run loop that the page is in no window at
            // all: too brief, some of them, for the samples to catch.
            var unwindowed: [Int] = []
            let looking = CFRunLoopObserverCreateWithHandler(
                nil,
                CFRunLoopActivity.allActivities.rawValue,
                true,
                0
            ) { _, _ in
                MainActor.assumeIsolated {
                    let now = Int((CACurrentMediaTime() - started) * 1000)
                    if web.window == nil, unwindowed.last != now {
                        unwindowed.append(now)
                    }
                }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), looking, .commonModes)
            func watch() {
                let showing = NSApp.windows
                    .filter { w in w.isVisible && NSScreen.screens.contains { $0.frame.intersects(w.frame) } }
                if !showing.isEmpty {
                    NSApp.hide(nil)
                }
                let view = web.bounds.size
                hosts.append([
                    "t": Int((CACurrentMediaTime() - started) * 1000),
                    // "held": kept unseen by its stage on the way out (see StageView.keep).
                    "in": web.window === hall ? (web.alphaValue == 0 ? "held" : "tab") : web
                        .window == nil ? "none" : "float",
                    "view": [Int(view.width), Int(view.height)],
                    "showing": showing.map { "\(type(of: $0))" },
                    "still": browser.floater
                        .covered ? (browser.floater.coveredByStill ? "frame" : "black") : "none",
                    "cover": tab.cover != nil,
                    "drawn": drawn(),
                ])
                guard CACurrentMediaTime() - started < seconds else {
                    return finish(view)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { watch() }
            }
            func finish(_ view: NSSize) {
                NotificationCenter.default.removeObserver(resized)
                CFRunLoopRemoveObserver(CFRunLoopGetMain(), looking, .commonModes)
                web.evaluateInSearch("[window.__benchFilm, window.__benchTurns, window.__benchWall]") { found in
                    MainActor.assumeIsolated {
                        giveBack()
                        let both = found as? [Any] ?? []
                        let rows = (both.first as? [[Any]] ?? []).map { $0.map { ($0 as? NSNumber)?.doubleValue ?? 0 } }
                        // Added to a frame's or a turn's time, puts it on the
                        // hosts' clock, which starts as the float is asked for.
                        let shift = both
                            .count > 2 ? Int(((both[2] as? NSNumber)?.doubleValue ?? 0) - startedWall * 1000) : 0
                        let turns = (both.count > 1 ? both[1] as? [[Any]] ?? [] : [])
                            .map { $0.map { ($0 as? NSNumber)?.intValue ?? 0 } }
                        let fill = { (part: CGFloat, whole: CGFloat) in
                            whole > 0 ? (part / whole * 1000).rounded() / 1000 : 0
                        }
                        let frames: [[String: Any]] = rows.filter { $0.count == 12 }.map { n in
                            // The picture inside the video's box, fitted as
                            // `contain` fits it, cut to what both the page
                            // and the view it ends up in show.
                            var picture = NSRect(x: n[3], y: n[4], width: n[5], height: n[6])
                            if n[7] > 0, n[8] > 0, n[5] > 0, n[6] > 0 {
                                let scale = min(n[5] / n[7], n[6] / n[8])
                                picture = NSRect(
                                    x: n[3] + (n[5] - n[7] * scale) / 2,
                                    y: n[4] + (n[6] - n[8] * scale) / 2,
                                    width: n[7] * scale,
                                    height: n[8] * scale
                                )
                            }
                            let seen = picture.intersection(NSRect(
                                x: 0,
                                y: 0,
                                width: min(n[1], view.width),
                                height: min(n[2], view.height)
                            ))
                            return [
                                "t": Int(n[0]),
                                "page": [Int(n[1]), Int(n[2])],
                                "video": [Int(n[5].rounded()), Int(n[6].rounded())],
                                "isolated": n[9] == 1,
                                "playing": n[10] == 1,
                                "seen": n[11] == 1,
                                "fill": seen.isNull ? [0, 0] : [
                                    fill(seen.width, view.width),
                                    fill(seen.height, view.height),
                                ],
                            ]
                        }
                        let result: [String: Any] = [
                            "view": [Int(view.width), Int(view.height)],
                            "frames": frames,
                            "hosts": hosts,
                            "sizes": sizes,
                            "turns": turns,
                            "shift": shift,
                            "unwindowed": unwindowed,
                        ]
                        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted]) {
                            try? data.write(to: URL(fileURLWithPath: path + ".json"))
                        }
                        answer(["frames": frames.count, "saved": path + ".json"])
                    }
                }
            }
            // A video paused while its page was out of sight — WebKit stops
            // a muted one nobody can see — started again, now that it can
            // be seen: in the page's own world, through its player where it
            // has one (YouTube's pauses a video started behind its back).
            // Then the page draws a few frames where it is, and moves.
            let start = """
            (function () {
              var v = document.querySelector('video'), p = document.getElementById('movie_player');
              if (!\(out) || !v || !v.paused) return 0;
              v.muted = true;
              if (p && p.playVideo) { if (p.mute) p.mute(); p.playVideo(); } else v.play();
              return 1;
            })();
            """
            web.evaluateJavaScript(start) { restarted, _ in
                MainActor.assumeIsolated {
                    DispatchQueue.main.asyncAfter(deadline: .now() + ((restarted as? Int) == 1 ? 1 : 0)) {
                        web.evaluateInSearch(record) { _ in
                            MainActor.assumeIsolated {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                    started = CACurrentMediaTime()
                                    startedWall = Date().timeIntervalSince1970
                                    watch()
                                    switch via {
                                    case "switch":
                                        browser.select(out ? other! : tab)
                                    case "app":
                                        let away = browser.prefs.floatsAway
                                        browser.prefs.floatsAway = true
                                        if out {
                                            browser.appLeft()
                                        } else {
                                            browser.appBack()
                                        }
                                        browser.prefs.floatsAway = away
                                    default:
                                        browser.toggleFloat()
                                    }
                                }
                            }
                        }
                    }
                }
            }

        case "layershot":
            // The window's layers as Core Animation holds them, without
            // asking any view to draw: what was last handed to the window
            // server, stale or not (film, by drawing the views afresh, shows
            // what they would draw now). "frames" pictures "every" seconds
            // apart; after the first, "action": "space" (⌃N to "index"),
            // "swipe" (two fingers, "dx"). "stage": the window first staged
            // off every screen (FoldFrames.stage), so it is drawn and its
            // glides run at the display's pace. Test runs, hidden, only.
            guard Store.testing, NSApp.isHidden else {
                answer(["error": "layershot is for hidden test runs"])
                return
            }
            guard let window = browser.window,
                  let root = window.contentView?.superview,
                  let top = root.layer,
                  let path = request["path"] as? String
            else {
                answer(["error": "layershot needs the window and a path"])
                return
            }
            if request["stage"] as? Bool == true,
               !FoldFrames.stage(window) {
                answer(["error": "the window would have shown"])
                return
            }
            let atLanding = request["action"] as? String == "space" && request["atLanding"] as? Bool == true
            let count = min(60, max(1, request["frames"] as? Int ?? 10))
            let every = min(1, max(0.005, request["every"] as? Double ?? 1.0 / 60))
            let scale = window.backingScaleFactor
            let started = CACurrentMediaTime()
            var shots: [[String: Any]] = []
            var pictures: [(Int, CGImage)] = []
            func finish() {
                for (at, image) in pictures {
                    let file = path + String(format: "-%02d.png", at)
                    if let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
                       (try? data.write(to: URL(fileURLWithPath: file))) != nil {
                        shots[at]["file"] = file
                    }
                }
                answer(["frames": shots, "scale": Double(scale)])
            }
            func capture() {
                let size = top.bounds.size
                // The column's side: the window's first 420 points across,
                // or with "wide" all of it.
                let across = request["wide"] as? Bool == true ? size.width : min(size.width, 420)
                let w = Int(across * scale), h = Int(size.height * scale)
                let shot: [String: Any] = [
                    "t": Int((CACurrentMediaTime() - started) * 1000),
                    "space": browser.space.name,
                ]
                if let ctx = CGContext(
                    data: nil,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.scaleBy(x: scale, y: scale)
                    top.render(in: ctx)
                    // Written once the filming is over.
                    if let image = ctx.makeImage() {
                        pictures.append((shots.count, image))
                    }
                }
                shots.append(shot)
            }
            func take(_ index: Int) {
                guard index < count else {
                    return finish()
                }
                capture()
                if index == 0 {
                    switch request["action"] as? String {
                    case "fold":
                        browser.toggleFold()
                    case "peek":
                        browser.peek(true)
                    case "unpeek":
                        browser.peek(false)
                    case "space":
                        if atLanding {
                            // The preview requires a glide even on a Mac using Reduce Motion.
                            let reduced = Motion.testReduceMotion
                            Motion.testReduceMotion = false
                            var watch: AnyCancellable?
                            // @Published sends before the change. Picture the layers already
                            // drawn for the incoming space while the old one is still active.
                            watch = browser.$spaceID.dropFirst().first().sink { _ in
                                watch = nil
                                capture()
                                DispatchQueue.main.async {
                                    window.contentView?.layoutSubtreeIfNeeded()
                                    window.displayIfNeeded()
                                    capture()
                                    Motion.testReduceMotion = reduced
                                    finish()
                                }
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                                guard watch != nil else {
                                    return
                                }
                                watch = nil
                                Motion.testReduceMotion = reduced
                                answer(["error": "space did not change"])
                            }
                        }
                        // Slid in through the map, as on screen.
                        SpaceSwipe.glidesHidden = true
                        browser.switchSpace(index: (request["index"] as? Int ?? 1) - 1)
                        SpaceSwipe.glidesHidden = false
                        if atLanding {
                            return
                        }
                    case "swipe":
                        let dx = request["dx"] as? Double ?? -160
                        SpaceSwipe.shared.start(for: browser)
                        SpaceSwipe.shared.began()
                        for step in 0..<8 {
                            DispatchQueue.main
                                .asyncAfter(deadline: .now() + Double(step) / 60) {
                                    SpaceSwipe.shared.moved(along: dx / 8)
                                }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0 / 60) { SpaceSwipe.shared.ended() }
                    default:
                        break
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + every) { take(index + 1) }
            }
            take(0)

        case "film":
            // The whole window, title bar and lights included, drawn every few
            // hundredths of a second while something animates — what a person
            // would see of it, from a probe started hidden that nobody sees.
            // The lights' own slide is a Core Animation one, which a drawing
            // doesn't show: where they are is reported beside each frame.
            guard Store.testing else {
                answer(["error": "film only works on a --test run"])
                return
            }
            guard let window = browser.window ?? Links.window,
                  let frame = window.contentView?.superview,
                  let path = request["path"] as? String,
                  !path.isEmpty
            else {
                answer(["error": "film needs something to do and a path"])
                return
            }
            if request["action"] as? String == "select", find(request, in: browser) == nil {
                answer(missing(request))
                return
            }
            let count = min(60, max(1, request["frames"] as? Int ?? 14))
            let every = min(0.5, max(0.01, request["every"] as? Double ?? 0.03))
            // The column's corner — the lights, the pins, the first rows — is
            // what moves; the whole window would take longer to draw than a
            // frame lasts. Written out once the filming is over.
            // With "bottom", the column's foot instead; with "whole", all of it.
            let corner = request["whole"] as? Bool == true ? frame.bounds
                : request["bottom"] as? Bool == true
                ? NSRect(x: 0, y: 0, width: min(380, frame.bounds.width), height: 200)
                : NSRect(x: 0, y: frame.bounds.height - 460, width: min(380, frame.bounds.width), height: 460)
            // The pages under it take a third of a second each to draw into a
            // picture, longer than the whole animation: they sit the filming
            // out, and come back after.
            func pages(in view: NSView) -> [NSView] {
                view is WKWebView ? [view] : view.subviews.flatMap(pages)
            }
            let resting = pages(in: frame).filter { !$0.isHidden }
            resting.forEach { $0.isHidden = true }
            var shots: [[String: Any]] = []
            var pictures: [NSBitmapImageRep] = []
            let started = CACurrentMediaTime()
            func take(_ index: Int) {
                guard index < count else {
                    resting.forEach { $0.isHidden = false }
                    for (index, picture) in pictures.enumerated() {
                        let file = path + String(format: "-%02d.png", index)
                        if let data = picture.representation(using: .png, properties: [:]),
                           (try? data.write(to: URL(fileURLWithPath: file))) != nil {
                            shots[index]["file"] = file
                        }
                    }
                    answer(["frames": shots])
                    return
                }
                var shot: [String: Any] = ["t": Int((CACurrentMediaTime() - started) * 1000)]
                if let picture = frame.bitmapImageRepForCachingDisplay(in: corner) {
                    frame.cacheDisplay(in: corner, to: picture)
                    pictures.append(picture)
                }
                if let bar = Fold.titlebar {
                    let moved = bar.layer?.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat ?? 0
                    let lifted = bar.layer?.presentation()?
                        .value(forKeyPath: "transform.translation.y") as? CGFloat ?? 0
                    shot["lights"] = [
                        "hidden": bar.isHidden,
                        "x": Int(moved.rounded()),
                        "y": Int(lifted.rounded()),
                        "flipped": bar.superview?.isFlipped ?? false,
                    ]
                }
                shots.append(shot)
                DispatchQueue.main.asyncAfter(deadline: .now() + every) { take(index + 1) }
            }
            take(0)
            switch request["action"] as? String {
            case "peek":
                browser.peek(true)
            case "unpeek":
                browser.peek(false)
            case "fold":
                browser.toggleFold()
            // The foot's button that lays every space out (SpacesSpread.swift).
            case "spread":
                browser.toggleSpacesSpread()
            // A panel dragged onto another's place (SpreadDrop): "from" and
            // "to", the spaces' places from 1.
            // A panel's name double-clicked and typed over (SpreadPanel):
            // "index", the space's place from 1, and "name".
            case "spreadRename":
                if let index = request["index"] as? Int, browser.spaces.indices.contains(index - 1) {
                    browser.renameFromSpread(browser.spaces[index - 1].id, to: request["name"] as? String ?? "")
                }
            // A panel's icon double-clicked and one picked from its list
            // (SpaceMenu.icons): "index", the space's place from 1, and
            // "icon", the item's name as the list shows it.
            case "spreadIcon":
                if let index = request["index"] as? Int, browser.spaces.indices.contains(index - 1) {
                    SpaceMenu.pickIcon(request["icon"] as? String ?? "", for: browser.spaces[index - 1], in: browser)
                }
            // A tab carried from one panel to another's (SpreadDrop): "from"
            // and "to", the spaces' places from 1, and "tab", the tab's
            // place on the "from" panel, from 1, blank tabs left out as the
            // panel leaves them out.
            case "spreadTab":
                let spaces = browser.spaces
                if let from = request["from"] as? Int,
                   let to = request["to"] as? Int,
                   let at = request["tab"] as? Int,
                   spaces.indices.contains(from - 1),
                   spaces.indices.contains(to - 1) {
                    let source = spaces[from - 1].id
                    let row = (source == browser.spaceID ? browser.tabs : browser.parked[source]?.tabs ?? [])
                        .filter { !$0.isBlank }
                    if row.indices.contains(at - 1) {
                        browser.moveFromSpread(row[at - 1].id, from: source, to: spaces[to - 1].id)
                    }
                }
            // A tab carried over another on its own panel (SpreadDrop): "space",
            // the space's place from 1, and "from" and "to", the two tabs'
            // places on the panel, from 1, blank tabs left out.
            case "spreadOrder":
                let spaces = browser.spaces
                if let index = request["space"] as? Int,
                   spaces.indices.contains(index - 1),
                   let from = request["from"] as? Int,
                   let to = request["to"] as? Int {
                    let space = spaces[index - 1].id
                    let row = (space == browser.spaceID ? browser.tabs : browser.parked[space]?.tabs ?? [])
                        .filter { !$0.isBlank }
                    if row.indices.contains(from - 1), row.indices.contains(to - 1) {
                        browser.reorderInSpread(row[from - 1].id, onto: row[to - 1].id, in: space)
                    }
                }
            // A tab's cross on its panel (SpreadRow): "space", the space's
            // place from 1, and "tab", the tab's place on the panel, from 1,
            // blank tabs left out.
            case "spreadClose":
                let spaces = browser.spaces
                if let index = request["space"] as? Int,
                   spaces.indices.contains(index - 1),
                   let at = request["tab"] as? Int {
                    let space = spaces[index - 1].id
                    let row = (space == browser.spaceID ? browser.tabs : browser.parked[space]?.tabs ?? [])
                        .filter { !$0.isBlank }
                    if row.indices.contains(at - 1) {
                        browser.closeFromSpread(row[at - 1].id, in: space)
                    }
                }
            // A space's groups on its panel (SpreadGroupHeading): "op" is
            // add, rename ("name"), toggle, order (onto group "onto"), carry
            // (to space "to"), or into, with "space" the space's
            // place from 1 and "group" the group's place on the panel from 1;
            // into carries tab "tab" of space "from" (places from 1, blanks
            // left out) onto the group's heading.
            case "spreadGroup":
                let spaces = browser.spaces
                guard let index = request["space"] as? Int, spaces.indices.contains(index - 1) else {
                    break
                }
                let space = spaces[index - 1].id
                let groups = browser.spreadGroups(space)
                let group = (request["group"] as? Int)
                    .flatMap { groups.indices.contains($0 - 1) ? groups[$0 - 1].id : nil }
                switch request["op"] as? String {
                case "add":
                    browser.addGroupInSpread(space)
                case "rename":
                    if let group {
                        browser.renameGroupInSpread(
                            group,
                            in: space,
                            to: request["name"] as? String ?? ""
                        )
                    }
                case "toggle":
                    if let group {
                        browser.toggleGroupInSpread(group, in: space)
                    }
                // Its heading carried along its own panel onto group "onto"'s
                // (place on the panel from 1).
                case "order":
                    if let group, let onto = request["onto"] as? Int, groups.indices.contains(onto - 1) {
                        browser.reorderGroupInSpread(group, onto: groups[onto - 1].id, in: space)
                    }
                // Its heading carried onto space "to"'s panel (place from 1).
                case "carry":
                    if let group, let to = request["to"] as? Int, spaces.indices.contains(to - 1) {
                        browser.moveGroup(group, from: space, toSpace: spaces[to - 1].id)
                    }
                case "into":
                    if let group,
                       let from = request["from"] as? Int,
                       spaces.indices.contains(from - 1),
                       let at = request["tab"] as? Int {
                        let source = spaces[from - 1].id
                        let row = (source == browser.spaceID ? browser.tabs : browser.parked[source]?.tabs ?? [])
                            .filter { !$0.isBlank }
                        if row.indices.contains(at - 1) {
                            browser.groupFromSpread(
                                row[at - 1].id,
                                from: source,
                                into: group,
                                in: space
                            )
                        }
                    }
                default:
                    break
                }
            case "spreadMove":
                let spaces = browser.spaces
                if let from = request["from"] as? Int,
                   let to = request["to"] as? Int,
                   spaces.indices.contains(from - 1),
                   spaces.indices.contains(to - 1) {
                    browser.moveSpaceInSpread(spaces[from - 1].id, onto: spaces[to - 1].id)
                }
            // The column let go at a width, as its edge is (sidebar.doorsUp).
            case "width":
                browser.prefs.sideWidth = CGFloat(request["width"] as? Double ?? Double(Metrics.side))
            case "select":
                if let tab = find(request, in: browser) {
                    browser.select(tab, taking: true)
                }
            case "swipe":
                // Two fingers along the column, a step every frame for the
                // first eight, then let go: the next space coming in, as a
                // hand brings it (dx, default -160).
                let dx = request["dx"] as? Double ?? -160
                SpaceSwipe.shared.start(for: browser)
                SpaceSwipe.shared.began()
                for step in 0..<8 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + every * Double(step)) {
                        SpaceSwipe.shared.moved(along: dx / 8)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + every * 8) { SpaceSwipe.shared.ended() }
            case "space":
                // ⌃N to the Nth space ("index", from 1), as the key makes it,
                // slid in as on screen.
                SpaceSwipe.glidesHidden = true
                browser.switchSpace(index: (request["index"] as? Int ?? 1) - 1)
                SpaceSwipe.glidesHidden = false
            default:
                break
            }

        case "strip":
            // The row of tabs across the top, drawn off screen at a width,
            // with what the browser has now — for what the row looks like
            // without a window on anybody's screen.
            // "appearance": "light" or "dark" rather than the Mac's. With it
            // come where each group's band was drawn, piece by piece
            // (GroupBand): the heading or tab under it and the piece itself,
            // [minX, maxX] in the row, by group. And every title drawn: what
            // it says, how wide it was laid out, and what of it is left once
            // cut as SwiftUI cuts it ("visible"), by tab and line. And where
            // each tab of the run was laid out, [minX, maxX] ("items").
            guard let path = request["path"] as? String else {
                answer(["error": "strip needs a path"])
                return
            }
            let width = request["width"] as? Double ?? 1100
            let host = NSHostingView(
                rootView: TabBar(browser: browser).frame(width: width, height: Metrics.strip)
                    .background(Palette.ground)
                    .environment(\.recordsBands, true)
            )
            host.frame = NSRect(x: 0, y: 0, width: width, height: Double(Metrics.strip))
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            switch request["appearance"] as? String {
            case "dark":
                window.appearance = NSAppearance(named: .darkAqua)
            case "light":
                window.appearance = NSAppearance(named: .aqua)
            default:
                window.appearance = NSApp.effectiveAppearance
            }
            TabBar.drawnBands = [:]
            TabBar.drawnTitles = [:]
            TabBar.drawnItems = [:]
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
                else {
                    answer(["error": "nothing drawn"])
                    return
                }
                host.cacheDisplay(in: host.bounds, to: picture)
                var bands: [String: [[String: Any]]] = [:]
                for (piece, drawn) in TabBar.drawnBands.sorted(by: { $0.value.band.minX < $1.value.band.minX }) {
                    let id = String(drawn.group.uuidString.prefix(8)).lowercased()
                    let name = piece == drawn.group ? "heading" : String(piece.uuidString.prefix(8)).lowercased()
                    bands[id, default: []].append([
                        "piece": name,
                        "item": [Double(drawn.item.minX), Double(drawn.item.maxX)],
                        "band": [Double(drawn.band.minX), Double(drawn.band.maxX)],
                        "height": Double(drawn.band.height),
                    ])
                }
                TabBar.drawnBands = [:]
                let titles: [[String: Any]] = TabBar.drawnTitles.sorted { $0.key < $1.key }.map { key, drawn in
                    let parts = key.split(separator: "/")
                    return [
                        "tab": String(parts[0]),
                        "line": String(parts.last ?? ""),
                        "text": drawn.text,
                        "width": Double(drawn.width),
                        "shown": drawn.shown,
                        "visible": Self.cut(
                            drawn.text,
                            to: drawn.width,
                            size: drawn.size,
                            medium: drawn.medium,
                            middle: drawn.middle
                        ),
                    ]
                }
                TabBar.drawnTitles = [:]
                let items = Dictionary(TabBar.drawnItems.map { id, rect in
                    (String(id.uuidString.prefix(8)).lowercased(), [Double(rect.minX), Double(rect.maxX)])
                }, uniquingKeysWith: { first, _ in first })
                TabBar.drawnItems = [:]
                do {
                    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    answer(["saved": path, "bands": bands, "titles": titles, "items": items])
                } catch {
                    answer(["error": error.localizedDescription])
                }
                window.contentView = nil
            }

        case "pdf":
            // The page on screen as File › Export as PDF… makes it, without
            // a save panel. A test path only: a real browser never lets the
            // bench write a file chosen behind its person's back.
            guard Store.testing else {
                answer(["error": "pdf only works on a --test run"])
                return
            }
            guard let path = request["path"] as? String, !path.isEmpty else {
                answer(["error": "pdf needs a path"])
                return
            }
            guard let tab = browser.active else {
                answer(["error": "page wasn't exported"])
                return
            }
            let file = URL(fileURLWithPath: path)
            browser.exportPDF(tab, to: file) { worked in
                answer(worked ? ["saved": file.path] : ["error": "page wasn't exported"])
            }

        case "devtools":
            // Developer tools packages (DevToolsPackages) in a test run pointed
            // at a feed of its own: `install`/`remove` an id, `pick` one,
            // `open` a menu item of the picked one on the tab in front,
            // `close` its tools there, `load` an installed one (its checks
            // run again). Always what is offered, installed, loaded and why
            // one failed, and whether the release checks apply.
            guard Store.testing else {
                answer(["error": "devtools only works on a --test run"])
                return
            }
            let packages = DevToolsPackages.shared
            let id = request["id"] as? String ?? ""
            switch request["action"] as? String {
            case "install":
                packages.install(id)
            case "remove":
                packages.remove(id)
            case "pick":
                packages.primaryID = id.isEmpty ? nil : id
            case "load":
                _ = packages.plugin(id)
            case "open":
                packages.open(request["item"] as? String ?? "", in: browser)
            case "close":
                if let web = browser.active?.built {
                    packages.loaded.values.forEach { $0.close(webView: web) }
                }
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                let web = browser.active?.built
                answer([
                    "release": !DevToolsPackages.testing,
                    "offered": packages.offered
                        .map { ["id": $0.id, "version": $0.version, "url": $0.url.absoluteString] },
                    "installed": packages.installed.keys.sorted(),
                    "loaded": packages.loaded.keys.sorted(),
                    "primary": packages.primary?.offer.id ?? "",
                    "open": web
                        .map { web in packages.loaded.filter { $0.value.isOpen(webView: web) }.keys.sorted() } ?? [],
                    "states": packages.states.mapValues { String(describing: $0) },
                    "folder": DevToolsPackages.folder.path,
                ])
            }

        case "update":
            // The updater, for a test run pointed at its own feed: `check`
            // is the menu's Check for Updates…, `disk` the Download button.
            guard Store.testing else {
                answer(["error": "update only works on a --test run"])
                return
            }
            let updater = Updater.shared
            switch request["action"] as? String {
            case "check":
                updater.checkByHand()
            case "disk":
                updater.openDisk()
            case "stage":
                // The notice's stage as told (UpdateNotice): "ready" or
                // "waiting" with a build, or "none".
                let build = request["build"] as? Int ?? Updater.build + 1
                let release = Updater.Release(
                    version: "test \(build)",
                    build: build,
                    archive: URL(fileURLWithPath: "/dev/null"),
                    dmg: URL(fileURLWithPath: "/dev/null"),
                    sha256: nil,
                    notes: nil,
                    minimumSystemVersion: nil
                )
                switch request["to"] as? String {
                case "ready":
                    updater.setStageForTest(.ready(release))
                case "waiting":
                    updater.setStageForTest(.waiting(release))
                case "offered":
                    updater.setStageForTest(.offered(release))
                case "fetching":
                    updater.setStageForTest(.fetching(release))
                default:
                    updater.setStageForTest(.none)
                }
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                answer([
                    "stage": String(describing: updater.stage),
                    "checking": updater.checking,
                    "disk": Updater.diskVerdict,
                    "fetchingDisk": updater.fetchingDisk,
                ])
            }

        case "consent":
            // The mark the Settings switch leaves (see Consent), in this test
            // world's own account: given, then granted or revoked if asked.
            guard Store.testing else {
                answer(["error": "consent only works on a --test run"])
                return
            }
            let before = Consent.given
            switch request["action"] as? String {
            case "grant":
                Consent.grant()
            case "revoke":
                Consent.revoke()
            default:
                break
            }
            answer(["before": before, "after": Consent.given])

        case "clientcert":
            // A site's certificate question in a test run (ClientCertificates):
            // "answer" sets what the next pickers choose — the identity at
            // `index`, or none (cancelled); "forget" drops this launch's
            // choices. Always the pickers so far and the sites remembered.
            guard Store.testing else {
                answer(["error": "clientcert only works on a --test run"])
                return
            }
            switch request["action"] as? String {
            case "answer":
                ClientCertificates.answerInTest = request["index"] as? Int
            case "forget":
                ClientCertificates.chosen.removeAll()
            default:
                break
            }
            answer([
                "asked": ClientCertificates.askedInTest,
                "chosen": ClientCertificates.chosen.keys.map { String($0.split(separator: " ").last ?? "") }.sorted(),
                "open": browser.certificateAsks.filter(\.open).count,
            ])

        case "fold":
            // The strip or the column as it comes out over the page once
            // folded (see Fold.swift), drawn off screen over red: whatever of
            // the page would show through it shows red. `picture` can't say —
            // it lays the page's own picture over everything drawn above it.
            guard Store.testing else {
                answer(["error": "fold only works on a --test run"])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "fold needs a path"])
                return
            }
            guard browser.folded,
                  browser.peeking
            else {
                answer(["error": "fold and peek first: ui folded on, ui peek on"])
                return
            }
            let width = request["width"] as? Double ?? 1100
            let size = NSSize(width: width, height: browser.prefs.sidebar ? 500 : 120)
            let host = NSHostingView(rootView: ZStack(alignment: .topLeading) {
                Color.red
                Fold(browser: browser, prefs: browser.prefs)
            }.frame(width: size.width, height: size.height))
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSApp.effectiveAppearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
                else {
                    answer(["error": "nothing drawn"])
                    return
                }
                host.cacheDisplay(in: host.bounds, to: picture)
                do {
                    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    answer(["saved": path])
                } catch {
                    answer(["error": error.localizedDescription])
                }
                window.contentView = nil
            }

        case "little":
            // A small window for a link, made without being shown (see
            // Little.swift); then kept into the row, or closed.
            switch request["what"] as? String ?? "" {
            case "keep":
                LittleWindow.all.last?.keep()
            case "keepIn":
                // A space picked from the menu beside Open in.
                guard let text = request["space"] as? String, let id = UUID(uuidString: text) else {
                    answer(["error": "little keepIn needs a space"])
                    return
                }
                LittleWindow.all.last?.keep(in: id)
            case "spaces":
                // The list under Open in's chevron, out or put away.
                if request["open"] as? Bool == false {
                    LittleWindow.all.last?.spaces.close()
                } else {
                    LittleWindow.all.last?.spaces.open = true
                }
            case "escape":
                // Escape on the newest one, as its key monitor has it.
                guard let little = LittleWindow.all.last,
                      let event = NSEvent.keyEvent(
                          with: .keyDown,
                          location: .zero,
                          modifierFlags: [],
                          timestamp: ProcessInfo.processInfo.systemUptime,
                          windowNumber: little.windowNumber,
                          context: nil,
                          characters: "\u{1b}",
                          charactersIgnoringModifiers: "\u{1b}",
                          isARepeat: false,
                          keyCode: 53
                      )
                else {
                    answer(["error": "little escape needs a small window"])
                    return
                }
                _ = LittleWindow.handle(event)
            case "picture":
                // The newest one's window drawn to a PNG at `path`: its line
                // and the list, if out; the page itself may draw blank.
                guard let little = LittleWindow.all.last,
                      let path = request["path"] as? String,
                      let view = little.contentView
                else {
                    answer(["error": "little picture needs a small window and a path"])
                    return
                }
                view.layoutSubtreeIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                    else {
                        answer(["error": "nothing drawn"])
                        return
                    }
                    view.cacheDisplay(in: view.bounds, to: picture)
                    do {
                        try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                        answer(["saved": path])
                    } catch {
                        answer(["error": error.localizedDescription])
                    }
                }
                return
            case "close":
                LittleWindow.all.last?.close()
            case "state":
                break
            case "look":
                break
            case "go":
                guard let text = request["url"] as? String, let url = URL(string: text) else {
                    answer(["error": "little go needs an address"])
                    return
                }
                LittleWindow.all.last?.tab.go(to: url)
            case "key":
                // ⌘ and a key on the newest one's page, as the app hands it
                // on: the small windows' key monitor, then the page. A hidden
                // window is never key, so a posted press would go elsewhere.
                // The menu bar is left out: what it would do is not checked.
                guard let little = LittleWindow.all.last,
                      let page = little.tab.built,
                      let chars = request["chars"] as? String,
                      let code = request["code"] as? Int,
                      let event = NSEvent.keyEvent(
                          with: .keyDown,
                          location: .zero,
                          modifierFlags: .command,
                          timestamp: ProcessInfo.processInfo.systemUptime,
                          windowNumber: little.windowNumber,
                          context: nil,
                          characters: chars,
                          charactersIgnoringModifiers: chars,
                          isARepeat: false,
                          keyCode: UInt16(code)
                      )
                else {
                    answer(["error": "little key needs a small window, chars and code"])
                    return
                }
                page.window?.makeFirstResponder(page)
                // One the page leaves unused WebKit sends back through the
                // app, where the small windows' monitor has it a second time.
                if let passed = LittleWindow.handle(event) {
                    page.keyDown(with: passed)
                }
            case "js":
                // Run in the newest one's page, with that page given the
                // keyboard, as a click into it would.
                guard let tab = LittleWindow.all.last?.tab, let js = request["js"] as? String else {
                    answer(["error": "little js needs a small window and js"])
                    return
                }
                tab.web.window?.makeFirstResponder(tab.web)
                tab.web.evaluateJavaScript(js) { value, error in
                    MainActor.assumeIsolated {
                        if let error {
                            answer(["error": error.localizedDescription])
                            return
                        }
                        answer(["value": Bench.plain(value)])
                    }
                }
                return
            case "lift":
                // A tab already in the row, into a small window (see
                // Browser.openInLittleWindow). `id` is the bench's short id,
                // looked for in every window, lifted by the window it is in.
                let found = request["id"] == nil ? browser.active.map { (browser, $0) }
                    : Browsers.all.lazy.compactMap { owner in self.find(request, in: owner).map { (owner, $0) } }.first
                guard let (owner, tab) = found else {
                    answer(["error": "no tab to lift"])
                    return
                }
                owner.openInLittleWindow(tab)
            default:
                guard let text = request["what"] as? String,
                      let url = URL(string: text)
                else {
                    answer(["error": "little needs a url, keep or close"])
                    return
                }
                LittleWindow.show(url, for: browser, front: false)
            }
            // Its own switcher (⌃Tab in a small window): the moons by
            // address, the planet's tabs as the bench names them.
            let sw = LittleWindow.switcher
            func address(_ id: Tab.ID?) -> String {
                guard let id else {
                    return ""
                }
                if let little = LittleWindow.holding(id) {
                    return little.tab.address?.absoluteString ?? ""
                }
                return browser.tabs.first { $0.id == id }.map { Bench.short($0) } ?? ""
            }
            answer([
                "switcher": [
                    "visible": sw.visible,
                    "selected": address(sw.selectedID),
                    "candidates": sw.candidates.map { address($0) },
                    "moons": sw.moons.map { address($0) },
                ] as [String: Any],
                "screens": LittleWindow.all.map { $0.tab.screens ?? 0 },
                "activeID": browser.activeID.map { String($0.uuidString.prefix(8)).lowercased() } ?? "",
                "fronted": address(LittleWindow.fronted),
                // What ⌘P in one printed (#2548).
                "printed": address(LittleWindow.printed),
                "littles": LittleWindow.all.map { $0.tab.address?.absoluteString ?? "" },
                // Darken pages in each (#2368): darkened, and how its site was seen.
                "littlesDusked": LittleWindow.all.map { $0.tab.dusked },
                "littlesSeen": LittleWindow.all.map { $0.tab.duskNative.map { $0 ? "dark" : "light" } ?? "" },
                // What each one's view has loaded: a tab only waiting to wake has none.
                "pages": LittleWindow.all.map { $0.tab.built?.url?.absoluteString ?? "" },
                // Each one's space chosen for it, "" for none (see Links.open).
                "space": LittleWindow.all.map { $0.chosenSpace?.uuidString ?? "" },
                // What the newest one's Open in says, and the spaces its menu lists.
                "openIn": LittleWindow.all.last.map { OpenInPill.choices(home: $0.home).label } ?? "",
                "spacesOut": LittleWindow.all.last?.spaces.open ?? false,
                "openInOthers": LittleWindow.all.last
                    .map { OpenInPill.choices(home: $0.home).others.map(\.name) } ?? [],
                "said": LittleWindow.all.last?.said ?? "",
                "zoom": LittleWindow.all.last?.tab.built.map { Double($0.pageZoom) } ?? 0,
                "failures": LittleWindow.all.map { $0.tab.failure ?? "" },
                // Private tabs left out of a real run's, as in `tabs`.
                "tabs": browser.tabs.filter { Store.testing || !$0.shy }
                    .map { ($0.pin != nil ? "PIN " : "") + ($0.address?.host() ?? "blank") },
                "active": browser.active.flatMap { Store.testing || !$0.shy ? $0.address?.host() : nil } ?? "",
            ])

        case "applescript":
            // What a script reads of each browser window and small window,
            // and the current profile (Scripting.swift), read directly as
            // ScriptProfilesTests reads them: no Apple event is sent.
            guard Store.testing else {
                answer(["error": "applescript only works on a --test run"])
                return
            }
            let read = { (window: NSWindow?) -> [String: Any] in
                [
                    "tabs": window?.scriptTabs.map(\.url) ?? [],
                    "current": window?.scriptCurrentTab?.url ?? NSNull(),
                    "space": window?.scriptSpace ?? NSNull(),
                    "profile": window?.scriptProfile ?? NSNull(),
                ]
            }
            answer([
                "windows": Browsers.all.map { read($0.window) },
                "littles": LittleWindow.all.map { read(NSApp.window(withWindowNumber: $0.windowNumber)) },
                "currentProfile": (NSApp.scriptCurrentProfile as? ScriptProfile)?.name ?? NSNull(),
            ])

        case "launcher":
            // The address field from any app (Launcher.swift), in its model
            // alone: on a run the bench drives the key is never asked of
            // macOS and the panel never shown. "fire" is the key pressed.
            guard Store.testing else {
                answer(["error": "launcher only works on a --test run"])
                return
            }
            let launcher = Launcher.shared
            let prefs = Shared.prefs
            switch request["action"] as? String ?? "state" {
            case "on":
                prefs.launcher = request["on"] as? Bool ?? true
            // ⇧⌘Space, as Settings offers it, or "none".
            case "key":
                prefs.launcherKey = (request["key"] as? String) == "none" ? nil : .suggested
            case "fire":
                launcher.toggle()
            // Return to a small window (Settings › From any app).
            case "little":
                prefs.launcherLittle = request["on"] as? Bool ?? true
            case "type":
                launcher.type(request["text"] as? String ?? "")
            case "pick":
                launcher.picked = request["index"] as? Int
            case "submit":
                launcher.submit()
            case "escape":
                launcher.dismiss()
            case "state":
                break
            default:
                answer(["error": "launcher takes on, key, little, fire, type, pick, submit, escape or state"])
                return
            }
            // A turn later, once the switch's and the key's sinks have run.
            DispatchQueue.main.async {
                let front = Browsers.front ?? browser
                answer([
                    "on": prefs.launcher,
                    "key": prefs.launcherKey?.combo.display ?? "",
                    "little": prefs.launcherLittle,
                    "littles": LittleWindow.all.map { $0.tab.address?.absoluteString ?? "" },
                    "wants": launcher.wants,
                    "registered": HotKey.isSet,
                    "up": launcher.up,
                    "typed": launcher.typed,
                    "offers": launcher.offers.map {
                        [
                            "url": $0.url.absoluteString,
                            "open": $0.tab != nil,
                            "kind": "\($0.kind)",
                        ]
                    },
                    // The window's own field, which the launcher's never shows in.
                    "editing": front.editing,
                    "windows": Browsers.all.filter { $0.isOpen && !$0.isPopup }.count,
                    "tabs": front.tabs.map {
                        [
                            "id": Bench.short($0),
                            "address": $0.address?.absoluteString ?? "",
                            "private": $0.shy,
                        ]
                    },
                    "active": front.active.map { Bench.short($0) } ?? "",
                ])
            }

        case "chooser":
            // The panel that asks which space a link opens in
            // (LinkChooserPanel.swift), in its controller alone: on a test
            // run it is never shown. "shown" is a link waiting there.
            guard Store.testing else {
                answer(["error": "chooser only works on a --test run"])
                return
            }
            let chooser = LinkChooserPanel.shared
            switch request["action"] as? String ?? "look" {
            case "ask":
                guard let text = request["url"] as? String,
                      let url = URL(string: text)
                else {
                    answer(["error": "ask needs a url"])
                    return
                }
                chooser.ask(url, sender: nil)
            case "key":
                // A key down as the panel's monitor hands it over: "flags"
                // held ("cmd", or the "numericPad" and "function" an arrow's
                // event carries), "chars" what it types, "repeat" held down.
                guard let code = (request["code"] as? Int).flatMap(UInt16.init(exactly:))
                else {
                    answer(["error": "key needs a code"])
                    return
                }
                let named: [String: NSEvent.ModifierFlags] = [
                    "cmd": .command,
                    "shift": .shift,
                    "ctrl": .control,
                    "opt": .option,
                    "numericPad": .numericPad,
                    "function": .function,
                ]
                let names = request["flags"] as? [String] ?? []
                let held = names.compactMap { named[$0] }
                guard held.count == names.count
                else {
                    answer(["error": "flags are cmd, shift, ctrl, opt, numericPad or function"])
                    return
                }
                let flags = NSEvent.ModifierFlags(held)
                let chars = request["chars"] as? String ?? ""
                guard let event = NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: 0,
                    context: nil,
                    characters: chars,
                    charactersIgnoringModifiers: chars,
                    isARepeat: request["repeat"] as? Bool == true,
                    keyCode: code
                ) else {
                    answer(["error": "no event"])
                    return
                }
                chooser.key(event)
            case "look":
                break
            default:
                answer(["error": "chooser takes ask, key or look"])
                return
            }
            answer([
                "shown": chooser.link != nil,
                "url": chooser.link.map { $0.absoluteString as Any } ?? NSNull(),
                "title": chooser.title,
                "address": chooser.address,
                "rows": chooser.rows.enumerated().map { index, row in
                    [
                        "name": row.name,
                        "digit": row.digit.map { $0 as Any } ?? NSNull(),
                        "picked": index == chooser.marked,
                    ] as [String: Any]
                },
                "always": chooser.always,
                "alwaysShown": chooser.alwaysShown,
                "gone": chooser.gone,
                "queued": chooser.queued,
            ])

        case "site":
            // The site card for the tab on screen, or one step in on its
            // connection, drawn off screen (see SiteCard.swift).
            guard Store.testing else {
                answer(["error": "site only works on a --test run — it would picture your tab"])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "site needs a path"])
                return
            }
            guard let tab = browser.active, !tab.isBlank else {
                answer(["error": "no page on screen"])
                return
            }
            let deeper = request["security"] as? Bool == true
            // On the ground: off screen there is no glass to stand on.
            let host =
                NSHostingView(rootView: AnyView(
                    SiteCard(browser: browser, tab: tab, deeper: deeper) {}.fixedSize()
                        .background(Palette.ground)
                ))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSApp.effectiveAppearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                host.frame = NSRect(origin: .zero, size: host.fittingSize)
                guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
                else {
                    answer(["error": "nothing drawn"])
                    return
                }
                host.cacheDisplay(in: host.bounds, to: picture)
                do {
                    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    answer(["saved": path])
                } catch {
                    answer(["error": error.localizedDescription])
                }
                window.contentView = nil
            }

        case "picked":
            // Tabs picked in the column moved together (MovePicked.swift,
            // idea 1092): into a pin folder or a group by the tab menu
            // ("via": "menu") or by a drag of `id` let go there ("via":
            // "drag"), and ⌘Z's undo of it. Test runs only.
            guard Store.testing else {
                answer(["error": "picked only works on a --test run"])
                return
            }
            func find(_ key: String) -> Tab? {
                guard let ref = (request[key] as? String)?.lowercased(), !ref.isEmpty else {
                    return nil
                }
                return browser.tabs.first { $0.id.uuidString.lowercased().hasPrefix(ref) }
            }
            let named = request["name"] as? String ?? ""
            let drag = request["via"] as? String == "drag"
            switch request["action"] as? String ?? "state" {
            case "folder":
                let into: UUID?
                if named == "none" {
                    into = nil
                } else if let folder = browser.pinFolders.first(where: { $0.name == named }) {
                    into = folder.id
                } else {
                    answer(["error": "no folder “\(named)”"])
                    return
                }
                if drag {
                    guard let tab = find("id") else {
                        answer(["error": "a drag needs id"])
                        return
                    }
                    browser.movePin(tab, to: PinTree.Place(
                        folder: into,
                        anchor: find("anchor")?.id,
                        after: request["after"] as? Bool ?? false
                    ))
                } else {
                    browser.movePins(browser.pickedTabs, into: into)
                }
            case "newFolder":
                // New Folder with N Pins.
                let picked = browser.pickedTabs
                guard let first = picked.first else {
                    answer(["error": "nothing picked"])
                    return
                }
                browser.undoableMove {
                    if let made = browser.newPinFolder(
                        named: named.isEmpty ? "New Folder" : named,
                        holding: first,
                        rename: false
                    ) {
                        browser.movePins(picked, into: made)
                    }
                }
            case "group":
                if drag {
                    guard let tab = find("id"), let group = browser.tabGroups.first(where: { $0.name == named }) else {
                        answer(["error": "a drag needs id and a group's name"])
                        return
                    }
                    browser.move(tab, toGroup: GroupDropTarget(
                        group: group.id,
                        member: find("member")?.id,
                        after: request["after"] as? Bool ?? false
                    ))
                } else if request["new"] as? Bool == true {
                    guard let id = browser.addTabGroup(containing: browser.pickedTabs)
                    else {
                        answer(["error": "nothing picked"])
                        return
                    }
                    if !named.isEmpty {
                        browser.renameTabGroup(id, to: named)
                    }
                    browser.editingGroupID = nil
                } else if named == "none" {
                    browser.move(browser.pickedTabs, toGroup: nil)
                } else if let group = browser.tabGroups.first(where: { $0.name == named }) {
                    browser.move(browser.pickedTabs, toGroup: group.id)
                } else {
                    answer(["error": "no group “\(named)”"])
                    return
                }
            case "undo":
                browser.undoMove()
            case "state":
                break
            default:
                answer(["error": "picked: state, folder, newFolder, group or undo"])
                return
            }
            let folders = browser.pinFolders, groups = browser.tabGroups
            answer([
                "row": browser.tabs.map { Bench.short($0) },
                "folderOf": Dictionary(browser.tabs.filter { $0.pin != nil }.map {
                    (Bench.short($0), $0.pinFolder.flatMap { id in folders.first { $0.id == id }?.name } ?? "")
                }, uniquingKeysWith: { a, _ in a }),
                "groupOf": Dictionary(browser.tabs.filter { $0.pin == nil }.map {
                    (Bench.short($0), $0.groupID.flatMap { id in groups.first { $0.id == id }?.name } ?? "")
                }, uniquingKeysWith: { a, _ in a }),
                "groups": groups.map(\.name),
                "folders": folders.map(\.name),
                "selected": browser.pickedTabs.map { Bench.short($0) },
                "canUndo": browser.canUndoMove,
            ])

        case "pinfolder":
            // Folders in pinned rows (PinFolders.swift), as the setting,
            // the menus and a drag make and change them, and the rows read
            // back as drawn. Test runs only: it rearranges your pins.
            guard Store.testing else {
                answer(["error": "pinfolder only works on a --test run"])
                return
            }
            let folders = browser.pinFolders
            func named(_ key: String) -> PinFolder? {
                guard let name = request[key] as? String, !name.isEmpty else {
                    return nil
                }
                return folders.first { $0.name == name } ?? folders
                    .first { $0.id.uuidString.lowercased().hasPrefix(name.lowercased()) }
            }
            func pinned(_ key: String) -> Tab? {
                guard let ref = (request[key] as? String)?.lowercased(), !ref.isEmpty else {
                    return nil
                }
                return browser.tabs.first { $0.id.uuidString.lowercased().hasPrefix(ref) }
            }
            func state(_ extra: [String: Any] = [:]) -> [String: Any] {
                let now = browser.pinFolders
                let name = { (id: UUID?) -> Any in id.flatMap { id in now.first { $0.id == id }?.name } ?? NSNull() }
                var out: [String: Any] = [
                    "setting": browser.prefs.pinFolders,
                    "rows": browser.prefs.showsPinRows,
                    "drawsFolders": browser.showsPinFolderRows,
                    "folders": now.map {
                        [
                            "id": $0.id.uuidString,
                            "name": $0.name,
                            "parent": name($0.parent),
                            "collapsed": $0.collapsed,
                            "depth": PinTree.depth(of: $0.id, in: now),
                            "feed": $0.feed?.absoluteString ?? NSNull(),
                            "items": ($0.items ?? []).map { [$0.title, $0.link.absoluteString] },
                            "failed": LiveFolders.failed.contains($0.id),
                        ] as [String: Any]
                    },
                    // kind, depth, title, folded: what the column draws.
                    "lines": browser.pinRowLines().map(\.described),
                    // The rows in the order the row (and pins.json) keeps them.
                    "order": browser.listedPins.map { [Bench.short($0), $0.name ?? $0.title, name($0.pinFolder)] },
                    "saved": Pins.defs(browser.spaceID).filter { $0.listed == true }
                        .map { [$0.title, name($0.folder)] },
                ]
                for (key, value) in extra {
                    out[key] = value
                }
                return out
            }
            switch request["action"] as? String ?? "state" {
            case "state":
                break
            case "on":
                // Pinned rows with it, which it means nothing without.
                browser.prefs.listsPins = true
                browser.prefs.pinFolders = true
                browser.pinsChanged(in: browser.spaceID)
            case "off":
                browser.prefs.pinFolders = false
            case "pin":
                // A tab pinned as a row, ready for a folder.
                guard let tab = pinned("id") else {
                    answer(missing(request))
                    return
                }
                if tab.pin == nil {
                    browser.pin(tab, listed: true)
                } else if !tab.listed {
                    browser.setListed(tab, true)
                }
            case "new":
                // New Folder, holding a pin (its menu's) or inside a folder
                // (a folder's menu's New Folder Inside).
                let tab = pinned("id")
                if request["id"] != nil, tab == nil {
                    answer(missing(request))
                    return
                }
                guard let made = browser.newPinFolder(
                    named: request["name"] as? String ?? "New Folder",
                    in: named("in")?.id,
                    holding: tab,
                    rename: false
                )
                else {
                    answer(["error": "no folder can be made there"])
                    return
                }
                answer(state(["made": made.uuidString]))
                return
            case "move":
                // Move to Folder, or with "anchor" where a drag lets it go.
                guard let tab = pinned("id") else {
                    answer(missing(request))
                    return
                }
                let into: UUID?
                if request["folder"] as? String == "none" {
                    into = nil
                } else if let folder = named("folder") {
                    into = folder.id
                } else {
                    answer(["error": "no folder “\(request["folder"] as? String ?? "")”"])
                    return
                }
                guard browser.takesFolder(tab)
                else {
                    answer(["error": "only a pinned row of this space goes in a folder"])
                    return
                }
                browser.movePin(
                    tab,
                    into: into,
                    anchor: pinned("anchor")?.id,
                    after: request["after"] as? Bool ?? false
                )
            case "fold", "open":
                guard let folder = named("name")
                else {
                    answer(["error": "no folder “\(request["name"] as? String ?? "")”"])
                    return
                }
                browser.setPinFolderFolded(folder.id, request["action"] as? String == "fold")
            case "peek":
                // A folded folder's peek (FolderPeek.swift): why it would not
                // open now and the pages it lists; "setting" turns its switch
                // first, and "open" clicks the row at that place.
                if let on = request["setting"] as? Bool {
                    browser.prefs.pinFolderPeek = on
                }
                guard let folder = named("name")
                else {
                    answer(["error": "no folder “\(request["name"] as? String ?? "")”"])
                    return
                }
                let pages = browser.folderPeek(folder.id)
                var out: [String: Any] = [
                    "peekOn": browser.prefs.pinFolderPeek,
                    "peek": pages.map(Bench.short),
                    "refusal": FolderPeek.refusal(folder.id, in: browser) ?? "",
                ]
                if let at = request["open"] as? Int {
                    guard pages.indices.contains(at) else {
                        answer(["error": "nothing at \(at) in that folder's peek"])
                        return
                    }
                    FolderPeek.open(pages[at], in: browser)
                    out["front"] = browser.active.map(Bench.short) ?? NSNull()
                }
                answer(state(out))
                return
            case "rename":
                guard let folder = named("name"),
                      let to = request["to"] as? String
                else {
                    answer(["error": "rename needs NAME TO"])
                    return
                }
                browser.renamePinFolder(folder.id, to: to)
            case "nest":
                guard let folder = named("name")
                else {
                    answer(["error": "no folder “\(request["name"] as? String ?? "")”"])
                    return
                }
                let parent = request["parent"] as? String == "none" ? nil : named("parent")?.id
                guard request["parent"] as? String == "none" || parent != nil
                else {
                    answer(["error": "no parent folder"])
                    return
                }
                guard PinTree.canMove(folder.id, into: parent, in: folders)
                else {
                    answer(["error": "too deep, or inside itself"])
                    return
                }
                browser.movePinFolder(folder.id, into: parent)
            case "delete":
                guard let folder = named("name")
                else {
                    answer(["error": "no folder “\(request["name"] as? String ?? "")”"])
                    return
                }
                browser.deletePinFolder(folder.id)
            case "live":
                // New Live Folder… with its address typed (LiveFolders.swift):
                // fetched, and the folder made from what it said.
                guard let url = Feed.address(request["url"] as? String ?? "")
                else {
                    answer(["error": "live needs a url"])
                    return
                }
                let parent = named("in")?.id
                Task { @MainActor in
                    switch await Feed.load(url) {
                    case .success(let read):
                        if let made = browser
                            .newLiveFolder(read, in: parent) {
                            answer(state(["made": made.uuidString]))
                        } else {
                            answer(state(["error": "a private window keeps no folders"]))
                        }
                    case .failure(let problem):
                        answer(state(["error": problem.said(url)]))
                    }
                }
                return
            case "refresh":
                // Refresh in a live folder's menu; answered once it is back.
                guard let folder = named("name"),
                      folder.isLive
                else {
                    answer(["error": "no live folder “\(request["name"] as? String ?? "")”"])
                    return
                }
                LiveFolders.refresh(folder.id, in: browser.spaceID)
                func wait(_ left: Int) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        if LiveFolders.isFetching(folder.id) && left > 0 {
                            wait(left - 1)
                        } else {
                            answer(state())
                        }
                    }
                }
                wait(150)
                return
            case "openitem":
                // A live folder's post clicked: its page in a new tab.
                guard let folder = named("name"),
                      let title = request["title"] as? String,
                      let item = folder.items?.first(where: { $0.title == title })
                else {
                    answer(["error": "no post “\(request["title"] as? String ?? "")” in that folder"])
                    return
                }
                browser.openFeedItem(item)
                answer(state([
                    "opened": item.link.absoluteString,
                    "front": browser.active.map { ["pinned": $0.pin != nil] } ?? NSNull(),
                ]))
                return
            case "drawn":
                // The column drawn off screen, as `column` draws it, and the
                // lines it drew read back: kind, depth, title, folded.
                // "roomy": Settings › Appearance › Roomier tabs first.
                if let roomy = request["roomy"] as? Bool {
                    browser.prefs.roomyTabs = roomy
                }
                let width = Double(browser.prefs.columnWidth)
                let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs).frame(
                    width: width,
                    height: 800
                ))
                host.frame = NSRect(x: 0, y: 0, width: width, height: 800)
                let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                SideBar.drawnPinLines = []
                SideBar.drawnPinFrames = [:]
                host.layoutSubtreeIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    host.layoutSubtreeIfNeeded()
                    // Each line's kind, title and drawn height, in order.
                    let heights = browser.pinRowLines().map { line -> [Any] in
                        let kind = line.described
                        return [kind[0], kind[2], SideBar.drawnPinFrames[line.id].map { Double($0.height) } ?? NSNull()]
                    }
                    answer(state([
                        "drawn": SideBar.drawnPinLines,
                        "heights": heights,
                        "row": Double(browser.prefs.sideRow),
                        "roomy": browser.prefs.roomyTabs,
                    ]))
                    window.contentView = nil
                }
                return
            case "carry":
                // A folder carried by its heading and let go, as the column's
                // drag does it: the column drawn off screen, the place worked
                // out from where its lines were drawn (PinTree.folderPlace),
                // and the folder moved there. "over": a folder's name or a
                // pin's id; "part": "top" (its upper third) or "middle"; or
                // "at": "above" or "below" every line.
                guard let folder = named("name")
                else {
                    answer(["error": "no folder “\(request["name"] as? String ?? "")”"])
                    return
                }
                let width = Double(browser.prefs.columnWidth)
                let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs).frame(
                    width: width,
                    height: 2000
                ))
                host.frame = NSRect(x: 0, y: 0, width: width, height: 2000)
                let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                SideBar.drawnPinFrames = [:]
                host.layoutSubtreeIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    host.layoutSubtreeIfNeeded()
                    defer { window.contentView = nil }
                    let lines = browser.pinRowLines()
                    let measured = lines.compactMap { line -> (line: PinTree.Line, frame: CGRect)? in
                        guard let rect = SideBar.drawnPinFrames[line.id] else {
                            return nil
                        }
                        switch line {
                        case .folder(let folder, let depth):
                            return (.folder(folder, depth: depth), rect)
                        case .pin(let tab, let depth):
                            return (.pin(tab.id, depth: depth), rect)
                        case .item(let item, let folder, let depth):
                            return (
                                .item(item, folder: folder, depth: depth),
                                rect
                            )
                        }
                    }
                    var owners: [UUID: UUID?] = [:]
                    for line in lines {
                        if case .pin(let tab, _) = line {
                            owners[tab.id] = tab.everywhere ? nil : tab.pinFolder
                        }
                    }
                    let y: CGFloat
                    switch request["at"] as? String {
                    case "above":
                        y = (measured.first?.frame.minY ?? 0) - 4
                    case "below":
                        y = (measured.last?.frame.maxY ?? 0) + 4
                    default:
                        let over = named("over")?.id ?? pinned("over")?.id
                        guard let over, let rect = SideBar.drawnPinFrames[over] else {
                            answer(["error": "nothing drawn for “\(request["over"] as? String ?? "")”"])
                            return
                        }
                        y = request["part"] as? String == "top" ? rect.minY + 2 : rect.midY + 2
                    }
                    let place = PinTree.folderPlace(
                        y: y,
                        lines: measured,
                        folders: browser.pinFolders,
                        pinFolder: owners,
                        carrying: folder.id
                    )
                    if let place {
                        browser.movePinFolder(folder.id, to: place)
                    }
                    let name = { (id: UUID?) -> Any in
                        id.flatMap { id in
                            browser.pinFolders.first { $0.id == id }?.name
                        } ?? NSNull()
                    }
                    answer(state([
                        "place": place
                            .map { ["parent": name($0.parent), "before": name($0.before)] as [String: Any] } ??
                            NSNull(),
                    ]))
                }
                return
            default:
                answer(
                    [
                        "error": "pinfolder: state|on|off|pin|new|move|fold|open|rename|nest|delete|live|refresh|openitem|drawn|carry",
                    ]
                )
                return
            }
            answer(state())

        case "column":
            // The column of tabs, drawn off screen at its width, with what the
            // browser has now — the rows, the card for a new space, the dots.
            guard Store.testing
            else {
                answer(["error": "column only works on a --test run — it would picture your tabs"])
                return
            }
            guard let path = request["path"] as? String else {
                answer(["error": "column needs a path"])
                return
            }
            let height = request["height"] as? Double ?? 600
            let width = Double(browser.prefs.columnWidth)
            let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs).frame(
                width: width,
                height: height
            ))
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSApp.effectiveAppearance
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
                else {
                    answer(["error": "nothing drawn"])
                    return
                }
                host.cacheDisplay(in: host.bounds, to: picture)
                do {
                    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    answer(["saved": path])
                } catch {
                    answer(["error": error.localizedDescription])
                }
                window.contentView = nil
            }

        case "profile":
            // The profiles (see Profiles.swift), for a test of what one keeps
            // apart. Test runs only: it makes and deletes profiles and windows.
            guard Store.testing else {
                answer(["error": "profile only works on a --test run"])
                return
            }
            let profiles = Profiles.shared
            let named = (request["name"] as? String).flatMap { name in profiles.list.first { $0.name == name } }
            switch request["action"] as? String ?? "list" {
            case "new":
                let made = profiles.add(named: request["name"] as? String ?? "Test")
                answer(["id": made.id.uuidString, "home": made.home.uuidString])
                return
            case "window":
                // A window of the profile, made while the app stays hidden.
                guard let named else {
                    answer(["error": "no such profile"])
                    return
                }
                Browsers.open(profile: named.id)
            case "rename":
                guard let named, let to = request["to"] as? String else {
                    answer(["error": "rename needs name and to"])
                    return
                }
                profiles.rename(named.id, to: to)
            case "delete":
                guard let named else {
                    answer(["error": "no such profile"])
                    return
                }
                profiles.delete(named.id)
            case "history":
                // This window's profile's history, newest first.
                answer([
                    "profile": profiles.profile(browser.profileID).name,
                    "history": browser.history.everything().map { $0.url.absoluteString },
                    "offers": browser.history.suggestions(for: request["typed"] as? String ?? "")
                        .map { $0.url.absoluteString },
                ])
                return
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                answer([
                    "profiles": profiles.list.map { profile -> [String: Any] in
                        [
                            "name": profile.name,
                            "id": profile.id.uuidString,
                            "home": profile.home.uuidString,
                            "spaces": Spaces.read(profile: profile.id).map(\.name),
                            "store": Profiles.store(profile.id).identifier?.uuidString ?? "default",
                        ]
                    },
                    "window": profiles.profile(browser.profileID).name,
                    "spaces": browser.spaces.map(\.name),
                    "badge": profiles.several,
                    "erasing": Store.settings.stringArray(forKey: "spaces.erasing") ?? [],
                    // The space names the dot has shown after a switch, in order.
                    "namesShown": SpaceDot.namesShown,
                ])
            }

        case "space":
            // The spaces, and switching between them, for a test of what a
            // space keeps apart. Test runs only: it moves your tabs about.
            guard Store.testing else {
                answer(["error": "space only works on a --test run"])
                return
            }
            switch request["action"] as? String ?? "" {
            case "new":
                browser.addSpace(
                    named: request["name"] as? String ?? "Test",
                    sharesSignIns: request["fresh"] as? Bool != true
                )
            case "go":
                browser.switchSpace(index: (request["index"] as? Int ?? 1) - 1)
            case "delete":
                browser.deleteSpace(browser.spaceID)
            case "swipe":
                // Two fingers sideways over the column, as the swipe reads
                // them — the trackpad's own events can't reach a probe in the back.
                let dx = request["dx"] as? Double ?? -120
                SpaceSwipe.shared.start(for: browser)
                SpaceSwipe.shared.began()
                for _ in 0..<12 {
                    SpaceSwipe.shared.moved(along: dx / 12)
                }
                SpaceSwipe.shared.ended()
            case "hold":
                // The fingers down and DX along, not yet let go — for a look
                // at the column mid-swipe.
                let dx = request["dx"] as? Double ?? -120
                SpaceSwipe.shared.start(for: browser)
                SpaceSwipe.shared.began()
                for _ in 0..<12 {
                    SpaceSwipe.shared.moved(along: dx / 12)
                }
            case "release":
                SpaceSwipe.shared.ended()
            case "move":
                if let index = request["index"] as? Int {
                    browser.moveSpace(browser.spaceID, to: index - 1)
                }
            case "signins":
                // Sign-ins › Signed In with Your Other Spaces / Signed Out,
                // with Its Own Cookies, as the space's menu chooses them.
                if let shared = request["shared"] as? Bool {
                    browser.setSpaceSignIns(browser.spaceID, to: shared)
                }
            case "colour":
                // The space on screen's colour, by index into Spaces.colours.
                browser.setSpaceColour(browser.spaceID, to: request["colour"] as? Int ?? 0)
            case "pick":
                // A choice in the Colour… picker, by what it is called there:
                // None, a colour, a ready-made gradient, or Custom.
                let name = request["choice"] as? String ?? ""
                let choice: SpaceLookChoice? = name == "None" ? SpaceLookChoice.none
                    : name == "Custom" ? .custom
                    : Spaces.colourNames.firstIndex(of: name).map(SpaceLookChoice.colour)
                    ?? SpaceGradient.presets.firstIndex { $0.name == name }.map(SpaceLookChoice.preset)
                guard let choice else {
                    answer(["error": "no choice “\(name)” in the picker"])
                    return
                }
                browser.chooseLook(browser.spaceID, choice)
            case "restore":
                // Escape in the picker: the look as it was, given as colour,
                // gradient and strength.
                let colours = request["colours"] as? [String] ?? []
                browser.restoreLook(
                    browser.spaceID,
                    colour: request["colour"] as? Int ?? 0,
                    gradient: colours.isEmpty ? nil : SpaceGradient(colours: colours),
                    strength: (request["strength"] as? String).flatMap(SpaceStrength.init(rawValue:))
                )
            case "strength":
                // The picker's Strength: subtle, rich or vivid.
                let name = request["strength"] as? String ?? ""
                guard let strength = SpaceStrength(rawValue: name) else {
                    answer(["error": "no strength “\(name)”"])
                    return
                }
                browser.setSpaceStrength(browser.spaceID, to: strength)
            case "gradient":
                // The space on screen's gradient, as the editor sets it:
                // colours ("#RRGGBB"), angle and grain; no colours removes it.
                let colours = request["colours"] as? [String] ?? []
                browser.setSpaceGradient(browser.spaceID, to: colours.isEmpty ? nil : SpaceGradient(
                    colours: colours,
                    angle: request["angle"] as? Double ?? SpaceGradient.defaultAngle,
                    grain: request["grain"] as? Bool ?? false
                ))
            case "menu":
                // A space chosen from the space's menu, by its title, as a click would.
                let menu = SpaceMenu.menu(for: browser)
                guard let at = menu.items
                    .firstIndex(where: { $0.title == request["title"] as? String && $0.action != nil })
                else {
                    answer(["error": "no such space in the menu"])
                    return
                }
                menu.performActionForItem(at: at)
            default:
                break
            }
            let out: [String: Any] = [
                // The space's menu as it would open: section headers and spaces,
                // with their ⌃ keys and the one ticked.
                "menu": SpaceMenu.menu(for: browser).items.map { item -> [String: Any] in
                    [
                        "title": item.title,
                        "header": item.isSectionHeader,
                        "key": item.keyEquivalent,
                        "on": item.state == .on,
                        "enabled": item.isEnabled,
                        "submenu": item.submenu?.items.map(\.title) ?? [],
                    ]
                },
                "every": browser.everySpace.map(\.name),
                "on": browser.prefs.usesSpaces,
                "current": browser.space.name,
                "home": browser.homeSpaceID.uuidString,
                "spaces": browser.spaces.map {
                    [
                        "name": $0.name,
                        "id": $0.id.uuidString,
                        "downloads": $0.downloads ?? "",
                        "shared": $0.sharesSignIns == true,
                        "own": Spaces.ownsStore($0.id),
                    ]
                },
                "parked": browser.parked.map { [$0.key.uuidString: $0.value.tabs.count] },
                // Another profile's space past either end, as a swipe draws
                // it (PeekBeyond), read again now as a stroke would.
                "beyond": { () -> [String: Any] in
                    browser.lookBeyond()
                    var out: [String: Any] = [:]
                    for step in [-1, 1] {
                        guard let page = browser.beyondPage(step) else {
                            continue
                        }
                        out[String(step)] = [
                            "space": page.space.name,
                            "live": page.live,
                            "tabs": page.row.tabs.map { $0.address?.absoluteString ?? "" },
                        ]
                    }
                    return out
                }(),
                "swipeAt": Double(browser.spaceSwipe),
                // The colour between two spaces as the rows go (WashMix):
                // each look by name ("None", a colour, or "Gradient"), and
                // how far from the one to the other.
                "mix": { () -> Any in
                    guard let now = browser.washMix.now else {
                        return ""
                    }
                    func name(_ look: SpaceLook?) -> String {
                        switch look {
                        case .colour(let colour)?:
                            return Spaces.colourNames.indices.contains(colour) ? Spaces
                                .colourNames[colour] : "\(colour)"
                        case .gradient?:
                            return "Gradient"
                        case nil:
                            return "None"
                        }
                    }
                    return [
                        "from": name(now.from),
                        "toward": name(now.toward),
                        "amount": Double(now.amount),
                    ] as [String: Any]
                }(),
                "tabs": browser.tabs.count,
                "making": browser.makingSpace,
                // The colour the chrome is washed with, by name; "" for none.
                "wash": browser.washColour.map { Spaces.colourNames[$0] } ?? (browser.wash == nil ? "" : "Gradient"),
                // The gradient the chrome is washed with, as drawn: its
                // colours held to the wash's band, its angle and grain.
                "gradient": { () -> Any in
                    guard case .gradient(let gradient)? = browser.wash else {
                        return ""
                    }
                    return [
                        "colours": gradient.drawn.map(\.hex),
                        "angle": gradient.angle,
                        "grain": gradient.grain,
                        "stops": gradient.stops().count,
                    ] as [String: Any]
                }(),
                // How strongly the chrome is washed, and with what, as drawn
                // in a light and a dark window: the opacity and the colours
                // toned for it (a gradient's ends, or the one colour).
                "strength": browser.washStrength.rawValue,
                "toned": { () -> Any in
                    let strength = browser.washStrength, look = browser.wash
                    func toned(_ dark: Bool) -> [String] {
                        switch look {
                        case .gradient(let gradient)?:
                            return gradient.drawn.map { strength.tone($0, dark: dark).hex }
                        case .colour(let colour)?:
                            guard let c = NSColor(Spaces.colours[colour]).usingColorSpace(.sRGB) else {
                                return []
                            }
                            return [strength.tone(
                                OKLab(r: c.redComponent, g: c.greenComponent, b: c.blueComponent),
                                dark: dark
                            ).hex]
                        case nil:
                            return []
                        }
                    }
                    guard look != nil else {
                        return ""
                    }
                    return [
                        "light": ["opacity": strength.opacity(dark: false), "colours": toned(false)],
                        "dark": ["opacity": strength.opacity(dark: true), "colours": toned(true)],
                    ]
                }(),
                // Each space's own colour and gradient, as kept.
                "looks": browser.spaces.map { space -> [String: Any] in
                    [
                        "name": space.name,
                        "colour": space.colour,
                        "gradient": space.gradient?.colours ?? [],
                        "strength": space.washStrength.rawValue,
                    ]
                },
                // The Colour… picker as it would open on the space on screen
                // (SpaceLookPicker): what is ringed and the preview's name.
                "picker": { () -> [String: Any] in
                    let kind: String, ringed: String
                    switch browser.space.lookChoice {
                    case .none:
                        (kind, ringed) = ("none", "None")
                    case .colour(let colour):
                        (kind, ringed) = ("colour", Spaces.colourNames[colour])
                    case .preset(let at):
                        (kind, ringed) = ("gradient", SpaceGradient.presets[at].name)
                    case .custom:
                        (kind, ringed) = ("custom", "")
                    }
                    return [
                        "kind": kind,
                        "ringed": ringed,
                        "preview": browser.space.lookName,
                        "strength": browser.space.washStrength.name,
                        "strengths": SpaceStrength.allCases.map(\.name),
                        "colours": ["None"] + Spaces.colourNames.dropFirst(),
                        "presets": SpaceGradient.presets.map(\.name),
                    ]
                }(),
                "swipe": Double(browser.spaceSwipe),
                // Each space off screen as a swipe draws it passing by
                // (Parked.drawn): its groups, folded or not, and their tabs.
                // And its pins, each the page that comes in with the space
                // when the same tab is used across spaces (arrivingRow), with
                // what its square draws of it: dimmed asleep, and its count.
                "drawn": Dictionary(uniqueKeysWithValues: browser.parked.keys.map { id in
                    let row = browser.arrivingRow(id)
                    let (groups, loose) = row.drawn(
                        groupsOn: browser.prefs.usesTabGroups,
                        splitView: browser.prefs.splitView
                    )
                    return (browser.spaces.first { $0.id == id }?.name ?? id.uuidString, [
                        "pins": row.tabs.filter { $0.pin != nil }.map {
                            ["id": Bench.short($0), "asleep": $0.asleep, "unread": $0.unread ?? ""] as [String: Any]
                        },
                        "groups": groups.map {
                            [
                                "name": $0.group.name,
                                "collapsed": $0.group.collapsed,
                                "tabs": $0.tabs.map(Bench.short),
                            ] as [String: Any]
                        },
                        "loose": loose.map(Bench.short),
                        "active": row.active.map { id in row.tabs.first { $0.id == id }.map(Bench.short) ?? "" } ?? "",
                    ] as [String: Any])
                }),
                "pages": Web.pages.allObjects
                    .map { $0.configuration.websiteDataStore.identifier?.uuidString ?? "default" },
            ]
            // And the stores WebKit keeps by identifier, a moment later —
            // what a deleted space should have taken with it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                WKWebsiteDataStore.fetchAllDataStoreIdentifiers { ids in
                    MainActor.assumeIsolated {
                        // What is still in the stores of deleted spaces — none, if deleting emptied them.
                        let erasing = (Store.settings.stringArray(forKey: "spaces.erasing") ?? []).compactMap(UUID.init)
                        guard request["records"] as? Bool == true, !erasing.isEmpty else {
                            answer(out.merging(["stores": ids.map(\.uuidString)]) { a, _ in a })
                            return
                        }
                        Task { @MainActor in
                            var left: [String: [String]] = [:]
                            for id in erasing where ids.contains(id) {
                                let records = await WKWebsiteDataStore(forIdentifier: id)
                                    .dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
                                left[id.uuidString] = records
                                    .map { "\($0.displayName): \($0.dataTypes.sorted().joined(separator: ","))" }
                            }
                            answer(out.merging(["stores": ids.map(\.uuidString), "erasingRecords": left]) { a, _ in a })
                        }
                    }
                }
            }

        case "split":
            splitCommand(request, browser: browser, answer)

        #if DEBUG
        case "local-markdown":
            MarkdownProbe.run(request, in: browser, answer)
        #endif

        case "ui":
            // Open or close the app's own panels, to reproduce what a person
            // did without a person.
            if let on = request["settings"] as? Bool {
                browser.tuning = on
            }
            if let on = request["passwords"] as? Bool, Store.testing {
                browser.managing = on
            }
            if let on = request["welcome"] as? Bool {
                browser.welcoming = on
            }
            if let on = request["history"] as? Bool {
                browser.recalling = on
            }
            if let on = request["downloads"] as? Bool {
                browser.hoarding = on
            }
            if let on = request["archive"] as? Bool {
                browser.archiving = on
            }
            if let on = request["bookmarks"] as? Bool {
                browser.bookmarking = on
            }
            // The Bring things over sheet: on, off, on at a browser by name,
            // or on for the extensions alone, as Settings › Extensions opens it.
            if let text = request["import"] as? String {
                browser.bringingExtensions = text == "extensions"
                browser.bringingIn = ["off", "false", "0", "no"].contains(text) ? nil
                    : ["on", "true", "1", "yes", "extensions"].contains(text) ? "" : text
            }
            // Search's own pages (InternalPages.swift): one shown by its
            // address as a link would open it, one reached from the page in
            // front as its own buttons do, and an address typed on the tab
            // in front.
            if let text = request["show"] as? String, let url = URL(string: text) {
                _ = browser.open(
                    url,
                    foreground: true
                )
            }
            if let text = request["lead"] as? String,
               let kind = InternalPage.Kind(rawValue: text) {
                browser.lead(to: InternalPage(kind))
            }
            if let text = request["go"] as? String, let url = URL(string: text) {
                browser.active?.go(to: url)
            }
            if let on = request["hidden"] as? Bool {
                browser.reviewing = on
            }
            // Hide Elements, on or off, as ⇧⌘H turns it (Browser.toggleHiding).
            if let on = request["hiding"] as? Bool, on != browser.veiling {
                browser.toggleHiding()
            }
            // Hidden on This Site's rows, as the pointer and the buttons use
            // them: resting on a row (and leaving), Restore, Restore all.
            if let selector = request["hiddenPeek"] as? String,
               let veil = browser.hereVeils.first(where: { $0.selector == selector }) {
                browser.peek(veil)
            }
            if request["hiddenLeave"] as? Bool == true {
                browser.stopPeeking()
            }
            if let selector = request["hiddenRestore"] as? String,
               let veil = browser.hereVeils.first(where: { $0.selector == selector }) {
                browser.restore(veil)
            }
            if request["hiddenRestoreAll"] as? Bool == true {
                browser.restoreAll()
            }
            if let look = (request["look"] as? String).flatMap(Look.init) {
                browser.prefs.look = look
            }
            if let side = request["side"] as? String {
                guard let position = SidebarPosition(rawValue: side) else {
                    answer(["error": "side needs left or right"])
                    return
                }
                browser.prefs.sidePosition = position
            }
            if let mode = (request["pages120"] as? String).flatMap(FastPages.init) {
                browser.prefs.fastPages = mode
            }
            if let on = request["dusk"] as? Bool {
                browser.prefs.darkensPages = on
            }
            if let on = request["captures"] as? Bool {
                browser.prefs.capturesPages = on
            }
            if let zoom = request["pageZoom"] as? Double {
                browser.prefs.pageZoom = zoom
            }
            if let on = request["sidebar"] as? Bool {
                browser.prefs.sidebar = on
            }
            // Swipe between pages, standing in for the Mac's own setting.
            if let on = request["swipepages"] as? Bool, Store.testing {
                Swipe.testing = on
            }
            // Ask.sure answered without a sheet: yes or no to every question
            // from now on, until "ask".
            if let yes = request["confirm"] as? Bool, Store.testing {
                Ask.testing = yes
            }
            // "ask": the real question again, as a person gets it.
            if request["confirm"] as? String == "ask" {
                Ask.testing = nil
            }
            if let on = request["spaces"] as? Bool {
                browser.prefs.usesSpaces = on
            }
            if let on = request["spacesOnCommand"] as? Bool {
                browser.prefs.spacesOnCommand = on
            }
            if let on = request["groups"] as? Bool, Store.testing {
                browser.prefs.usesTabGroups = on
            }
            if let on = request["sharedpins"] as? Bool {
                browser.prefs.sharesPins = on
            }
            if let on = request["hides"] as? Bool {
                browser.prefs.sideHides = on
            }
            if let on = request["cards"] as? Bool {
                browser.prefs.cards = on
            }
            if let on = request["glass"] as? Bool, Store.testing {
                browser.prefs.glass = on
            }
            if let on = request["shield"] as? Bool, Store.testing {
                browser.prefs.shielded = on
            }
            if let on = request["address"] as? Bool {
                browser.prefs.showsAddress = on
            }
            // Settings › Videos wait for a click, moved as its switch moves it.
            if let on = request["waits"] as? Bool, Store.testing {
                browser.prefs.waitsForPlay = on
            }
            // Settings › Auto-play's Allow All, moved as the menu moves it.
            if let on = request["playsound"] as? Bool, Store.testing {
                browser.prefs.playsSound = on
            }
            // Settings › Privacy's two switches (see Privacy.swift).
            if let on = request["gpc"] as? Bool, Store.testing {
                browser.prefs.sendsPrivacySignal = on
            }
            if let on = request["clickids"] as? Bool, Store.testing {
                browser.prefs.removesClickIDs = on
            }
            if let on = request["folded"] as? Bool {
                browser.folded = on
            }
            // The window's own full screen as the chrome sees it, without
            // the window going there: a test run never takes the screen.
            if let on = request["fullscreen"] as? Bool, Store.testing {
                browser.fullScreen = on
            }
            // What macOS's menu bar brought down takes of the window's top in
            // full screen, as the window would say it (FullScreenReveal),
            // set without the window going there.
            if let inset = request["reveal"] as? Double, Store.testing {
                browser.revealInset = CGFloat(inset)
            }
            if let on = request["peek"] as? Bool {
                browser.peeking = on
            }
            // Settings › Keyboard & Mouse › Peek stays with its tab, moved as
            // its switch moves it.
            if let on = request["peekstays"] as? Bool {
                browser.prefs.peekStays = on
            }
            // A peek at a link (Peek.swift): its two buttons.
            if let what = request["peeklink"] as? String {
                if what == "keep" {
                    browser.keepPeek()
                } else if what == "beside" {
                    browser.keepPeek(beside: true)
                } else {
                    browser.closePeek()
                }
            }
            // The address of the tab on screen being edited in the tab, with
            // this typed, and that edit let go of by a click elsewhere.
            if let text = request["edittab"] as? String, let tab = browser.active {
                browser.beginTabEdit(tab)
                browser.tabDraft = text
            }
            // Every group heading measured this much narrower than it is
            // drawn, as another macOS's fonts can make it (TabBar.measures).
            if let short = request["headingShortfall"] as? Double,
               Store.testing {
                GroupHeading.testShortfall = CGFloat(short)
            }
            // The tab on screen clicked again: its address opened, as typed
            // into nothing yet, the site card under it.
            if request["opentab"] as? Bool == true, let tab = browser.active {
                browser.beginTabEdit(tab)
            }
            // The tab on screen clicked as its row hears it: `clicktab`, the
            // click's count, 2 for a double-click's second.
            if let clicks = request["clicktab"] as? Int, let tab = browser.active {
                browser.clickedTabOnScreen(
                    tab,
                    clicks: clicks
                )
            }
            // The address kept in sight clicked: its field, in place, as
            // AddressLine's own click opens it.
            if request["inline"] as? Bool == true, !browser.editing {
                browser.edit(inAddressLine: true)
            }
            // The tab's menu › Site Information… on the tab on screen.
            // `siteinfoid`: on that tab (a pin, say), as its own menu does.
            if request["siteinfo"] as? Bool == true,
               let tab = (request["siteinfoid"] as? String)
                   .flatMap({ id in browser.tabs.first { $0.id.uuidString.lowercased().hasPrefix(id.lowercased()) } }) ??
                   browser.active {
                if Browser.offersSiteInformation(tab) {
                    browser.showSiteInformation(tab)
                } else {
                    answer(["error": "Site Information… isn't offered for that tab"])
                    return
                }
            }
            // The card's Block Ads and Trackers line, switched as a click on
            // its switch does: the setting for the site, the page reloaded.
            if let on = request["cardblocker"] as? Bool,
               let tab = SiteCardPanel.shownTab,
               let host = SiteCard.blockerHost(tab, browser) {
                Shield.shared.pause(host, !on)
                tab.reload()
            }
            // Rename, as the tab's right-click menu and Tabs › Rename Tab begin it.
            if request["renametab"] as? Bool == true, let tab = browser.active {
                browser.beginTabRename(tab)
            }
            if request["finishedit"] as? Bool == true {
                browser.finishTabEdit()
            }
            if #available(macOS 15.4, *), let on = request["extensions"] as? Bool {
                Extensions.shared.menuOpen = on
            }
            // Settings › Privacy › Clear › Cache, answered once every store
            // of the profile has let go of it.
            if request["clearcache"] as? Bool == true {
                browser.clearCache { answer(["ok": true]) }
                return
            }
            // History › Clear…'s other two lines, Cookies and sign-ins
            // answered once every store of the profile is emptied.
            if request["clearhistory"] as? Bool == true {
                browser.clearHistory()
            }
            if request["clearsites"] as? Bool == true {
                browser.clearSites { answer(["ok": true]) }
                return
            }
            answer(["ok": true])

        case "sidepanel":
            // The side panel (SidePanel.swift): what is in it, and, in a test
            // run, JavaScript in its extension page, or closing it.
            let web = SidePanelPages.shared.web(in: browser)
            var content: [String: Any] = ["kind": "none"]
            switch browser.sidePanel {
            case .page(let id, let url, let tab):
                content = [
                    "kind": "page",
                    "extension": id,
                    "url": url.absoluteString,
                    "tab": tab.map { $0.uuidString } ?? "",
                ]
            case .site(let url, let space):
                content = [
                    "kind": "site",
                    "url": url.absoluteString,
                    "space": space.uuidString,
                    "store": web.map { $0.configuration.websiteDataStore.isPersistent } ?? false,
                    "sameStore": web
                        .map { $0.configuration.websiteDataStore === Spaces.store(for: browser.spaceID) } ?? false,
                    "profileStore": web
                        .map { page in
                            Spaces.stores(of: browser.profileID).contains { $0 === page.configuration.websiteDataStore }
                        } ?? false,
                    "inspectable": web
                        .map {
                            if #available(macOS 13.3, *) {
                                return $0.isInspectable
                            } else {
                                return false
                            }
                        } ??
                        false,
                    "developerExtras": web
                        .flatMap { $0.configuration.preferences.value(forKey: "developerExtrasEnabled") as? Bool } ??
                        false,
                ]
                .merging(SidePanelPages.shared.siteReport(in: browser)) { a, _ in a }
            case .downloads:
                content = ["kind": "downloads"]
            case nil:
                break
            }
            // Where the panel's page and every page sit in the window, from
            // its top-left corner, in points: [x, y, width, height].
            func spot(_ view: NSView?) -> [Int] {
                guard let view, let window = view.window else {
                    return []
                }
                let r = view.convert(view.bounds, to: nil)
                return [Int(r.minX), Int(window.frame.height - r.maxY), Int(r.width), Int(r.height)]
            }
            func webs(in view: NSView?) -> [WKWebView] {
                guard let view else {
                    return []
                }
                if let web = view as? WKWebView {
                    return [web]
                }
                return view.subviews.flatMap(webs)
            }
            let all = webs(in: (browser.window ?? Links.window)?.contentView)
            var state: [String: Any] = [
                "shown": browser.sidePanelShown,
                "held": browser.sidePanelHeld,
                "content": content,
                "width": Double(browser.prefs.sidePanelWidth),
                "page": web?.url?.absoluteString ?? "",
                "title": web?.title ?? "",
                "loading": web?.isLoading ?? false,
                "opensWindows": web?.configuration.preferences
                    .javaScriptCanOpenWindowsAutomatically ?? false,
            ]
            state["frame"] = spot(web)
            state["pages"] = all.filter { $0 !== web }.map(spot)
            state["cards"] = browser.asCards
            state["windowWidth"] = Int((browser.window ?? Links.window)?.frame.width ?? 0)
            state["tabs"] = browser.tabs.count
            switch request["action"] as? String ?? "state" {
            case "eval":
                guard Store.testing else {
                    answer(["error": "sidepanel eval only works on a --test run"])
                    return
                }
                guard let web, let js = request["js"] as? String else {
                    answer(["error": "no panel page"])
                    return
                }
                web.evaluateJavaScript(js) { value, error in
                    if let error {
                        answer(["error": error.localizedDescription])
                    } else {
                        answer(["value": Bench.plain(value)])
                    }
                }
            case "touch":
                // A real click in the panel's page, as the event watcher
                // records one (Extensions.touched). Test runs only.
                guard Store.testing else {
                    answer(["error": "sidepanel touch only works on a --test run"])
                    return
                }
                if #available(macOS 15.4, *),
                   case .page(let id, _, _) = browser
                       .sidePanel {
                    Extensions.touched[Extensions.of(browser.profileID).scoped(id)] = Date()
                }
                answer(state)
            case "close":
                guard Store.testing else {
                    answer(["error": "sidepanel close only works on a --test run"])
                    return
                }
                browser.closeSidePanel()
                answer(["shown": browser.sidePanelShown])
            case "site":
                // A website into the panel, as View › Side Panel puts one
                // there (or the tab's menu, with "tab"). Test runs only.
                guard Store.testing else {
                    answer(["error": "sidepanel site only works on a --test run"])
                    return
                }
                if let id = request["tab"] as? String,
                   let tab = browser.tabs.first(where: { $0.id.uuidString.lowercased().hasPrefix(id.lowercased()) }) {
                    browser.openInSidePanel(tab)
                } else if let url = (request["url"] as? String).flatMap(URL.init(string:)) {
                    browser.showSiteInPanel(url)
                }
                answer(["shown": browser.sidePanelShown])
            case "crash":
                // The panel's website told its process is gone, as WebKit
                // tells a crash. Test runs only.
                guard Store.testing else {
                    answer(["error": "sidepanel crash only works on a --test run"])
                    return
                }
                SidePanelPages.shared.siteCrashed(in: browser)
                answer(SidePanelPages.shared.siteReport(in: browser))
            case "totab":
                guard Store.testing else {
                    answer(["error": "sidepanel totab only works on a --test run"])
                    return
                }
                browser.sitePanelToTab()
                answer(["shown": browser.sidePanelShown, "tabs": browser.tabs.count])
            default:
                answer(state)
            }

        case "popups":
            // The windows a tab's page was refused, as its sign offers them
            // (BlockedPopups.swift), and the sites allowed. open (newest is
            // 0), allow and remove do what the sign and Settings › Privacy
            // do: test runs only, they open tabs and change settings.
            let action = request["action"] as? String ?? "state"
            guard Store.testing || ["state", "sites"].contains(action) else {
                answer(["error": "popups \(action) only works on a --test run"])
                return
            }
            let sites: () -> [String: Any] = { ["allowed": browser.prefs.popupSites.sorted()] }
            if action == "sites" {
                answer(sites())
                return
            }
            if action == "remove" {
                guard let site = request["site"] as? String else {
                    answer(["error": "popups remove needs a site"])
                    return
                }
                browser.prefs.popupSites.remove(site)
                answer(sites())
                return
            }
            guard let tab = find(request, in: browser) else {
                answer(missing(request))
                return
            }
            let state: () -> [String: Any] = {
                [
                    "blocked": tab.blockedPopups.map { $0.url?.absoluteString ?? "" },
                    "openable": tab.blockedPopups.map { BlockedPopups.openable($0.url) != nil },
                    "sign": !tab.blockedPopups.isEmpty,
                    "site": BlockedPopups.site(of: tab.pageAddress) ?? "",
                    "allowed": browser.prefs.popupSites.sorted(),
                    "tabAllowed": tab.popupSites.sorted(),
                ]
            }
            switch action {
            case "state":
                answer(state())
            case "open":
                let index = request["index"] as? Int ?? 0
                let newest = Array(tab.blockedPopups.reversed())
                guard newest.indices.contains(index) else {
                    answer(["error": "no blocked pop-up \(index)"])
                    return
                }
                let opened = browser.openBlocked(newest[index], from: tab)
                var reply = state()
                if let opened {
                    reply["opened"] = describe(opened)
                    reply["openedOpener"] = opened.opener?.uuidString ?? ""
                }
                answer(reply)
            case "allow":
                browser.allowPopups(from: tab)
                answer(state())
            default:
                answer(["error": "popups state|open|allow|remove|sites"])
            }

        case "sitestyle":
            // A site's own style written as the editor writes it (see
            // SiteStyles.swift), and what the store then holds. Test runs
            // only: it writes styles.json.
            guard Store.testing else {
                answer(["error": "sitestyle only works on a --test run"])
                return
            }
            guard let host = request["host"] as? String else {
                answer(["error": "sitestyle needs host"])
                return
            }
            if let on = request["on"] as? Bool {
                browser.prefs.sitesStyles = on
            }
            if let css = request["css"] as? String {
                SiteStyles.shared.set(css, on: host)
            }
            // "pull": [DX, DY], the editor's corner dragged that far, as its
            // grip does it; kept as letting go keeps it.
            if let pull = request["pull"] as? [Double], pull.count == 2 {
                StylePanel.keep(StylePanel.pulled(
                    StylePanel.kept,
                    by: CGSize(width: pull[0], height: pull[1]),
                    room: browser.window?.contentView?.bounds.size
                ))
            }
            let size = StylePanel.kept
            answer([
                "on": SiteStyles.shared.on,
                "css": SiteStyles.shared.css(on: host) ?? "",
                "written": SiteStyles.shared.written(on: host),
                "editing": browser.styling ?? "",
                "size": [Double(size.width), Double(size.height)],
                "least": [Double(StylePanel.least.width), Double(StylePanel.least.height)],
            ])

        case "extensions", "ext-add", "ext-crx", "ext-fetches", "ext-folder", "ext-safari", "ext-press", "ext-remove",
             "ext-reload",
             "ext-page", "ext-popup", "ext-menu", "ext-pin", "ext-shot", "ext-answer", "ext-check", "ext-enable",
             "ext-private",
             "ext-sites", "capture", "capture-stop":
            guard #available(macOS 15.4, *) else {
                answer(["error": "extensions need macOS 15.4"])
                return
            }
            extensionCommand(verb, request, browser: browser, answer)

        default:
            answer(["error": "unknown command “\(verb)”", "commands": [
                "tabs",
                "open",
                "cookies",
                "go",
                "openmark",
                "tiles",
                "close",
                "wait",
                "sleep",
                "select",
                "text",
                "nowplaying",
                "agent",
                "kept",
                "eval",
                "picturemenu",
                "click",
                "type",
                "submit",
                "shot",
                "snap",
                "probe",
                "key",
                "textcheck",
                "resize",
                "hit",
                "pointer",
                "film",
                "float",
                "window",
                "pages",
                "picture",
                "pdf",
                "place",
                "group",
                "tospace",
                "field",
                "bookmark",
                "marks",
                "menu",
                "keyeq",
                "fill",
                "pin",
                "middle",
                "windows",
                "alive",
                "quit",
                "towindow",
                "news",
                "pull",
                "magnify",
                "wheel",
                "notches",
                "space",
                "split",
                "strip",
                "column",
                "fold",
                "consent",
                "devtools",
                "update",
                "site",
                "little",
                "ui",
                "import",
                "import-preview",
                "import-file",
                "import-file-start",
                "import-file-status",
                "import-file-cancel",
                "remove-folder",
                "passwords",
                "accounts",
                "find",
                "answer",
                "visible",
                "seam",
                "ai",
                "notifications",
                "popups",
                "suggest",
                "translate",
                "profile",
                "settings",

                "tabs",
                "open",
                "cookies",
                "go",
                "openmark",
                "tiles",
                "close",
                "wait",
                "sleep",
                "select",
                "text",
                "nowplaying",
                "player",
                "agent",
                "eval",
                "click",
                "type",
                "submit",
                "shot",
                "snap",
                "probe",
                "key",
                "textcheck",
                "resize",
                "hit",
                "pointer",
                "film",
                "float",
                "window",
                "pages",
                "picture",
                "pdf",
                "place",
                "group",
                "tospace",
                "field",
                "bookmark",
                "marks",
                "menu",
                "keyeq",
                "fill",
                "pin",
                "middle",
                "windows",
                "alive",
                "quit",
                "towindow",
                "news",
                "pull",
                "magnify",
                "wheel",
                "notches",
                "space",
                "split",
                "strip",
                "column",
                "fold",
                "consent",
                "devtools",
                "update",
                "site",
                "little",
                "ui",
                "import",
                "import-preview",
                "import-file",
                "import-file-start",
                "import-file-status",
                "import-file-cancel",
                "remove-folder",
                "passwords",
                "accounts",
                "find",
                "answer",
                "visible",
                "seam",
                "ai",
                "notifications",
                "popups",
                "suggest",
                "translate",
                "profile",
                "settings",
            ]])
        }
    }

    /// A small model bridge for offline split regressions. The browser model is
    /// the system under test; this command is deliberately unavailable in the
    /// browser somebody is using because its actions move and close tabs.
    /// Where a page lent to the recording pill was before, for `recording`.
    static var lentFrom: [ObjectIdentifier: WeakView] = [:]
    final class WeakView {
        weak var view: NSView?
        init(_ view: NSView?) {
            self.view = view
        }
    }

    /// The view a `split mouse … to: view` press landed on, for the rest of it.
    private weak var pressed: NSView?

    private func splitCommand(
        _ request: [String: Any],
        browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        guard Store.testing else {
            answer(["error": "split only works on a --test run"])
            return
        }

        func reply(_ extra: [String: Any] = [:]) {
            answer(splitState(browser).merging(extra) { _, new in new })
        }
        func tab(_ field: String = "id") -> Tab? {
            guard let id = request[field] as? String else {
                return nil
            }
            return find(["id": id], in: browser)
        }

        switch request["action"] as? String ?? "state" {
        case "state":
            reply()

        case "enabled":
            guard let on = request["on"] as? Bool else {
                answer(["error": "split enabled needs on"])
                return
            }
            browser.prefs.splitView = on
            reply()

        case "group":
            guard let page = tab() else {
                answer(["error": "split group needs id"])
                return
            }
            if let id = (request["group"] as? String).flatMap(UUID.init) {
                browser.move(page, toGroup: id)
            } else if request["group"] as? String == "none" {
                browser.move(page, toGroup: nil)
            } else {
                _ = browser.addTabGroup(containing: page)
            }
            reply()

        case "collapse":
            guard let id = (request["group"] as? String).flatMap(UUID.init) else {
                answer(["error": "split collapse needs group UUID"])
                return
            }
            browser.toggleTabGroup(id)
            reply()

        case "step":
            browser.step(request["direction"] as? Int ?? 1)
            reply()

        case "moveSpace":
            guard let page = tab(), let id = (request["spaceID"] as? String).flatMap(UUID.init) else {
                answer(["error": "split moveSpace needs id and spaceID"])
                return
            }
            browser.move(page, toSpace: id) { reply() }

        case "moveWindow":
            guard let page = tab() else {
                answer(["error": "split moveWindow needs id"])
                return
            }
            let target = (request["targetWindow"] as? Int).flatMap { n in
                Browsers.all.indices.contains(n - 1) ? Browsers.all[n - 1] : nil
            }
            browser.moveToWindow(page, target)
            reply(["windows": Browsers.all.count])

        case "rows":
            reply(["rows": browser.allRows().mapValues { row in
                ["tabs": row.tabs.count, "splits": row.splits.count, "active": row.active] as [String: Any]
            }])

        case "mouse":
            guard let window = browser.window,
                  let points = request["points"] as? [[Double]],
                  !points.isEmpty,
                  points.allSatisfy({ $0.count == 2 })
            else {
                answer(["error": "split mouse needs two or more [x,y] window points"])
                return
            }
            // "hold": the button stays down after the last point; "resume":
            // it was already down, so the first point is a drag — a drag in
            // two calls, looked at in between. "clicks": 2 for a double-click.
            let hold = request["hold"] as? Bool == true
            let resume = request["resume"] as? Bool == true
            let clicks = request["clicks"] as? Int ?? 1
            let direct = request["to"] as? String == "view"
            for (index, coordinates) in points.enumerated() {
                let type: NSEvent.EventType = index == 0 && !resume ? .leftMouseDown
                    : index == points.count - 1 && !hold ? .leftMouseUp : .leftMouseDragged
                let point = NSPoint(x: coordinates[0], y: Double(window.frame.height) - coordinates[1])
                guard let event = NSEvent.mouseEvent(
                    with: type,
                    location: point,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: index,
                    clickCount: clicks,
                    pressure: type == .leftMouseUp ? 0 : 1
                ) else {
                    continue
                }
                // Through the app, as a hand's arrive, one turn of the run
                // loop apart: its monitors see them, though a hidden window
                // hands them to no view. "view": straight to the view under
                // the press instead, as `tap` does, for what the view itself
                // does with them.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02 * Double(index)) {
                    guard direct else {
                        NSApp.sendEvent(event)
                        return
                    }
                    if type == .leftMouseDown {
                        let root = window.contentView?.superview
                        self.pressed = root.flatMap { $0.hitTest($0.convert(point, from: nil)) }
                    }
                    switch type {
                    case .leftMouseDown:
                        self.pressed?.mouseDown(with: event)
                    case .leftMouseDragged:
                        self.pressed?.mouseDragged(with: event)
                    default:
                        self.pressed?.mouseUp(with: event)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02 * Double(points.count) + 0.4) { reply() }

        case "open":
            guard let url = (request["url"] as? String).flatMap(URL.init(string:)) else {
                answer(["error": "split open needs a URL"])
                return
            }
            let source = request["from"] == nil ? browser.active : tab("from")
            let page = browser.open(
                url,
                foreground: request["foreground"] as? Bool ?? true,
                atEnd: request["atEnd"] as? Bool ?? false,
                from: source
            )
            reply(["resultID": Bench.short(page)])

        case "private":
            if let url = (request["url"] as? String).flatMap(URL.init(string:)) {
                browser.openShy(url)
            } else {
                browser.newShyTab()
            }
            reply()

        case "bench":
            guard let url = (request["url"] as? String).flatMap(URL.init(string:)) else {
                answer(["error": "split bench needs a URL"])
                return
            }
            let page = browser.benchOpen(url)
            house(page)
            reply(["resultID": Bench.short(page)])

        case "start":
            browser.startSplit()
            reply()

        case "pair":
            guard let dragged = tab(), let target = tab("with") else {
                answer(["error": "split pair needs id and with"])
                return
            }
            let side = request["side"] as? String ?? "left"
            guard let edge = TabSplit.Edge(rawValue: side) else {
                answer(["error": "split pair side must be left, right, top or bottom"])
                return
            }
            // "whole": on that edge of the whole split, as a drop on the page does.
            browser.pair(dragged, with: target, on: edge, whole: request["whole"] as? Bool ?? false)
            reply()

        case "focus", "select":
            guard let page = tab() else {
                answer(["error": "split focus needs id"])
                return
            }
            if request["action"] as? String == "select" {
                browser.select(page, taking: true)
            } else {
                browser.focusPane(page)
            }
            reply()

        case "detach":
            guard let page = tab() else {
                answer(["error": "split detach needs id"])
                return
            }
            browser.detachSplit(page)
            reply()

        case "fraction":
            guard let pair = request["split"] as? String,
                  let id = UUID(uuidString: pair),
                  let fraction = request["fraction"] as? Double
            else {
                answer(["error": "split fraction needs split UUID and fraction"])
                return
            }
            browser.setSplitFraction(id, fraction: fraction)
            reply()

        case "close":
            guard let page = tab() else {
                answer(["error": "split close needs id"])
                return
            }
            browser.close(page)
            reply()

        case "closeTab":
            // Close Tab as a hand asks for it — ⌘W, the row's cross, its
            // menu — where a tab in a group is put away (Browser.closeTab).
            guard let page = tab() else {
                answer(["error": "split closeTab needs id"])
                return
            }
            browser.closeTab(page)
            reply()

        case "newTab":
            reply(["resultID": Bench.short(browser.newTab())])

        case "launch":
            // ⌘T as the key asks for it, the floating field and all.
            browser.launch()
            reply()

        case "reopen":
            browser.reopen()
            reply()

        case "insert":
            guard let url = (request["url"] as? String).flatMap(URL.init(string:)),
                  let index = request["index"] as? Int
            else {
                answer(["error": "split insert needs URL and index"])
                return
            }
            // Its window's store, not the space last in front's (#2276).
            let page = Tab(
                shy: browser.privateWindow,
                configuration: Web.configuration(shy: browser.privateWindow, space: browser.spaceID)
            )
            browser.prepare(page)
            browser.insert(page, at: index)
            page.go(to: url)
            reply(["resultID": Bench.short(page)])

        case "move":
            guard let page = tab(), let index = request["to"] as? Int else {
                answer(["error": "split move needs id and to"])
                return
            }
            browser.move(page, to: index)
            reply()

        case "drop":
            guard let page = tab() else {
                answer(["error": "split drop needs id"])
                return
            }
            browser.dropTabIntoStrip(page, before: tab("before"))
            reply()

        case "clear":
            // The line's Clear, with the pinned rows on (Browser.clearTabs).
            browser.clearTabs()
            reply()

        case "space":
            switch request["spaceAction"] as? String {
            case "new":
                browser.addSpace(named: request["name"] as? String ?? "Split test")
            case "go":
                guard let id = (request["spaceID"] as? String).flatMap(UUID.init) else {
                    answer(["error": "split space go needs a UUID"])
                    return
                }
                browser.switchSpace(to: id)
            default:
                answer(["error": "split space action must be new or go"])
                return
            }
            reply()

        case "sleep":
            guard let page = tab() else {
                answer(["error": "split sleep needs id"])
                return
            }
            browser.sleep(page) { result in reply(["sleepResult": result]) }

        case "age":
            // As if the tab had been left `seconds` ago (see Closing.swift).
            guard let page = tab() ?? browser.parkedTabs.first(where: { Bench.short($0) == request["id"] as? String }),
                  let seconds = request["seconds"] as? Double
            else {
                answer(["error": "split age needs id and seconds"])
                return
            }
            page.touch(at: Date().addingTimeInterval(-seconds))
            page.letGo = nil
            reply()

        case "name":
            // Named, or its name taken away with none.
            guard let page = tab() else {
                answer(["error": "split name needs id"])
                return
            }
            page.name = request["name"] as? String
            reply()

        case "tidy":
            browser.closeLeftAlone()
            // Each close waits for the page to say it holds nothing typed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { reply() }

        case "save":
            browser.writeSession(now: true)
            // And pins.json, which goes by the Disk queue: a test reads it
            // the moment this answers, and a busy machine can leave it behind.
            Disk.drain()
            reply()

        case "closeOthers":
            guard let page = tab() else {
                answer(["error": "split closeOthers needs id"])
                return
            }
            browser.closeOthers(but: page)
            reply()
        case "keys":
            // The keys handed to a page's view, as the key-view loop would.
            guard let page = tab(), let web = page.built, let window = web.window else {
                answer(["error": "split keys needs the id of a page on screen"])
                return
            }
            window.makeFirstResponder(web)
            reply()
        case "motion":
            // The pictures moving on the stage now (see PaneStage.animate).
            func stage(in view: NSView) -> PaneStage? {
                if let stage = view as? PaneStage {
                    return stage
                }
                for sub in view.subviews {
                    if let found = stage(in: sub) {
                        return found
                    }
                }
                return nil
            }
            guard let root = browser.window?.contentView?.superview, let found = stage(in: root) else {
                answer(["error": "no split stage in this window"])
                return
            }
            if let index = request["drag"] as? Int, let to = request["to"] as? [Double], to.count == 2 {
                found.dragDivider(index, to: CGPoint(x: to[0], y: to[1]))
                found.layoutSubtreeIfNeeded()
            }
            reply([
                "motion": found.motionNow,
                "dividers": found.dividerFrames,
                "pages": found.pageFrames,
                "stage": [Double(found.bounds.width), Double(found.bounds.height)],
            ])
        case "pose":
            // A card as a page's question would put up, with no page waiting
            // on it: a page that asks is held by WebKit until it is answered,
            // and a picture of the window would wait on it too.
            guard let page = tab() else {
                answer(["error": "split pose needs id"])
                return
            }
            browser.paneQuestions.append(PaneQuestion(
                tab: page.id,
                host: request["host"] as? String ?? "example.com",
                message: request["message"] as? String ?? "",
                kind: .confirm,
                reply: { _, _ in }
            ))
            reply()
        case "answer":
            // The first question the page asked, answered as its card would.
            guard let page = tab(), let question = browser.paneQuestions.first(where: { $0.tab == page.id }) else {
                answer(["error": "split answer needs the id of a page with a question"])
                return
            }
            browser.answer(question, ok: request["ok"] as? Bool ?? true, text: request["text"] as? String)
            reply()
        case "add":
            // Tabs › Add Page to Split View: an empty page beside the one
            // with the keys, while the split on screen has room.
            browser.addPaneToSplit()
            reply()
        case "leave":
            // A tab menu's Remove from Split View: this page out, the
            // others together (of two, both apart).
            guard let page = tab() else {
                answer(["error": "split leave needs id"])
                return
            }
            browser.leaveSplit(page)
            reply()
        case "sizes":
            guard let pair = request["split"] as? String,
                  let id = UUID(uuidString: pair),
                  let sizes = request["sizes"] as? [Double]
            else {
                answer(["error": "split sizes needs split UUID and sizes"])
                return
            }
            browser.setSplitSizes(id, sizes, across: request["across"] as? [Double])
            reply()
        case "moveIn":
            // A page's capsule › Move Left (by -1) or Move Right (by 1).
            guard let page = tab(),
                  let step = request["by"] as? Int
            else {
                answer(["error": "split moveIn needs id and by"])
                return
            }
            browser.moveInSplit(page, by: step)
            reply()
        case "hover":
            // The pointer come to rest over the middle of this page, as the
            // stage hears it move there; with no id, gone from the pages.
            // Handed to the stage itself: a hidden window passes no moves on.
            func stage(in view: NSView) -> PaneStage? {
                if let stage = view as? PaneStage {
                    return stage
                }
                for sub in view.subviews {
                    if let found = stage(in: sub) {
                        return found
                    }
                }
                return nil
            }
            guard let window = browser.window,
                  let root = window.contentView?.superview,
                  let found = stage(in: root)
            else {
                answer(["error": "no split stage in this window"])
                return
            }
            let page = tab()
            let point = page?.built
                .map { web in web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil) } ?? .zero
            guard let event = NSEvent.mouseEvent(
                with: .mouseMoved,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 0,
                pressure: 0
            ) else {
                answer(["error": "split hover made no event"])
                return
            }
            if page == nil {
                found.mouseExited(with: event)
            } else {
                found.mouseMoved(with: event)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { reply() }
        case "swap":
            browser.swapSplit()
            reply()
        case "even":
            browser.evenSplit()
            reply()
        case "closeBoth":
            browser.closeSplit()
            reply()
        case "dismiss":
            browser.dismiss()
            reply()
        case "side":
            browser.focusPane(onLeft: request["left"] as? Bool ?? true)
            reply()
        case "openIn":
            guard let page = tab() else {
                answer(["error": "split openIn needs id"])
                return
            }
            browser.openInSplit(page)
            reply()
        case "shiftPick":
            guard let page = tab() else {
                answer(["error": "split shiftPick needs id"])
                return
            }
            browser.extendTabSelection(to: page, modifiers: .shift)
            reply()
        case "pressReload":
            // Press the rendered button through accessibility. A hidden
            // window doesn't deliver pointer events to SwiftUI buttons.
            let help = request["stop"] as? Bool == true ? "Stop   ⌘." : ShortcutStore.shared.tip(
                "Reload",
                "view.reload"
            )
            AXUIElementSetAttributeValue(
                AXUIElementCreateApplication(getpid()),
                "AXEnhancedUserInterface" as CFString,
                kCFBooleanTrue
            )
            func press(_ element: AnyObject) -> Bool {
                if element is WKWebView {
                    return false
                }
                if element.accessibilityHelp?() == help {
                    return element.isAccessibilityEnabled?() == true && element.accessibilityPerformPress?() == true
                }
                return (element.accessibilityChildren?() ?? []).contains { press($0 as AnyObject) }
            }
            guard let window = browser.window, press(window) else {
                answer(["error": "could not press \(help)"])
                return
            }
            reply()
        case "pick":
            // ⌘-clicks in the column on exactly these tabs, from no selection.
            guard let ids = request["ids"] as? [String] else {
                answer(["error": "split pick needs ids"])
                return
            }
            let picked = ids.compactMap { find(["id": $0], in: browser) }
            browser.clearTabSelection()
            for page in picked {
                browser.extendTabSelection(to: page, modifiers: .command)
            }
            // The first ⌘-click picks the page in front too, as in the column.
            if let front = browser.active,
               !picked.contains(where: { $0 === front }),
               browser.selectedTabIDs.contains(front.id) {
                browser.extendTabSelection(to: front, modifiers: .command)
            }
            reply()
        case "pairPicked":
            // The tab menu's Open 2 Tabs in Split View, right-clicked on id.
            browser.pairPickedTabs(focus: tab())
            reply()
        case "closePicked":
            // The tab menu's Close Tabs, right-clicked among the picked.
            browser.closePickedTabs()
            reply()
        case "fill":
            guard let blank = tab(), let page = tab("with") else {
                answer(["error": "split fill needs id and with"])
                return
            }
            browser.fill(blank, with: page)
            reply()

        default:
            answer(["error": "unknown split action"])
        }
    }

    private func splitState(_ browser: Browser) -> [String: Any] {
        func short(_ id: UUID?) -> Any {
            guard let id, let tab = browser.tabs.first(where: { $0.id == id }) else {
                return NSNull()
            }
            return Bench.short(tab)
        }
        return [
            "tabs": browser.tabs.map { tab in
                [
                    "id": Bench.short(tab),
                    "title": tab.title,
                    // What its row says (Tab.label), and the name you gave it.
                    "label": tab.label,
                    "name": tab.name ?? "",
                    "url": tab.address?.absoluteString ?? "",
                    "blank": tab.isBlank,
                    // One of Search's own pages (InternalPages.swift), by its address.
                    "internal": tab.page?.url.absoluteString ?? "",
                    "canBack": tab.canGoBack,
                    "canForward": tab.canGoForward,
                    "built": tab.built != nil,
                    "shy": tab.shy,
                    "bench": tab.bench,
                    "asleep": tab.asleep,
                    // Its page in another window (Twins.takeLivePage), and
                    // whether the picture of it is up under the word.
                    "away": tab.away,
                    "covered": tab.cover != nil,
                    "pinned": tab.pin != nil,
                    "awakeReason": browser.awake(because: tab) ?? "",
                    "staysReason": browser.stays(because: tab) ?? "",
                    // How long it counts as left (Closing.swift), and when
                    // you last looked, for ⌃Tab: letting go moves only the first.
                    "idle": Date().timeIntervalSince(tab.leftSince),
                    "looked": Date().timeIntervalSince(tab.touched),
                    // Which web view holds its page, while it has one: the
                    // same after a pin or an unpin, as nothing was loaded again.
                    "web": tab.built.map { String(UInt(bitPattern: ObjectIdentifier($0).hashValue), radix: 16) } ?? "",
                    // Whether its page is in a window, and kept there unseen
                    // for a call (StageView.calls); whether it is on one; and
                    // whether the keys would go to it.
                    "inWindow": tab.built?.window != nil,
                    "heldForCall": tab.built
                        .map { web in (web.superview as? StageView)?.holdsCall(web) == true } ?? false,
                    "onCall": tab.built.map { StageView.onCall($0) } ?? false,
                    // Whether a covered window hides the page from WebKit
                    // (Tab.settleAwake): off while on a call.
                    "occlusionDetection": tab.built.map { NativePiP.occlusionDetectionEnabled($0) } ?? false,
                    "hasKeys": tab.built.map { web in
                        (web.window?.firstResponder as? NSView).map { $0 === web || $0.isDescendant(of: web) } ?? false
                    } ?? false,
                ] as [String: Any]
            },
            "splits": browser.splits.map { pair in
                [
                    "id": pair.id.uuidString,
                    "left": short(pair.left),
                    "right": short(pair.right),
                    "fraction": pair.fraction,
                    "tabs": pair.tabs.map { short($0) },
                    "sizes": pair.sizes,
                    "axis": pair.axis.rawValue,
                    "lanes": pair.lanes,
                    "across": pair.across,
                    "focused": short(pair.focused),
                ] as [String: Any]
            },
            "activeID": short(browser.activeID),
            "displayedIDs": browser.displayedTabs.map { Bench.short($0) },
            "visibleIDs": browser.tabs.filter { browser.visibleTabIDs.contains($0.id) }.map { Bench.short($0) },
            "shownIDs": browser.shownTabs.map { Bench.short($0) },
            "groups": browser.tabGroups.map { ["id": $0.id.uuidString, "collapsed": $0.collapsed] as [String: Any] },
            "groupIDs": browser.tabs.map { $0.groupID?.uuidString ?? "" },
            "enabled": browser.prefs.splitView,
            "finding": browser.finding,
            // Hide Elements pointing, and the last thing Search said.
            "veiling": browser.veiling,
            "announced": browser.announcement ?? "",
            "needle": browser.needle,
            "findStatus": browser.findStatus ?? "",
            "pins": browser.tabs.filter { $0.pin != nil }.map { Bench.short($0) },
            // Every pin kept as a row, drawn so or not (Tab.listed).
            "listed": browser.tabs.filter { $0.pin != nil && $0.listed }.map { Bench.short($0) },
            // The pins as the column draws them: squares, and rows under them
            // (a split pinned whole is rows, the rows on or off).
            "squares": browser.squarePins.map { Bench.short($0) },
            "pinRows": browser.listedPins.map { Bench.short($0) },
            // What ⇧⌘T would bring back, as its menu item says it.
            "reopenTitle": browser.reopenTitle,
            "ghosts": browser.ghosts.count,
            // The pins every space shows (Pins.shared), and which cookie
            // store each pin's tab signs in with.
            "everywhere": browser.tabs.filter { $0.pin != nil && $0.everywhere }.map { Bench.short($0) },
            "pinStores": Dictionary(
                uniqueKeysWithValues: browser.tabs.filter { $0.pin != nil }
                    .map { (Bench.short($0), $0.store.identifier?.uuidString ?? "default") }
            ),
            // What pages of the pair asked, oldest first (see PaneQuestion).
            "questions": browser.paneQuestions.map { question in
                [
                    "tab": short(question.tab),
                    "host": question.host,
                    "message": question.message,
                    "kind": {
                        switch question.kind { case .alert:
                            "alert"
                        case .confirm:
                            "confirm"
                        case .prompt:
                            "prompt" }
                    }(),
                ]
            },
            "held": browser.heldDialogs.mapValues(\.count).reduce(into: [String: Int]()) { out, entry in
                if let tab = browser.tabs.first(where: { $0.id == entry.key }) {
                    out[Bench.short(tab)] = entry.value
                }
                // A peek hidden behind another tab waits too (see Browser.ask).
                if entry.key == browser.peekTab?.id {
                    out["peek"] = entry.value
                }
            },
            "paneFrames": browser.tabs.compactMap { tab -> [String: Any]? in
                guard let web = tab.built, let window = browser.window, web.window === window else {
                    return nil
                }
                let frame = web.convert(web.bounds, to: nil)
                return [
                    "id": Bench.short(tab),
                    "x": Double(frame.minX),
                    "y": Double(window.frame.height - frame.maxY),
                    "width": Double(frame.width),
                    "height": Double(frame.height),
                ]
            },
            "spaceID": browser.spaceID.uuidString,
            "spaceIDs": browser.spaces.map { $0.id.uuidString },
            // Tabs picked in the column (⌘- or ⇧-click), and what Open 2 Tabs
            // in Split View would pair: off while the menu's item is off.
            "selected": browser.tabs.filter { browser.selectedTabIDs.contains($0.id) }.map { Bench.short($0) },
            "pickedPair": browser.pickedPair.map { [Bench.short($0.left), Bench.short($0.right)] } ?? [],
            // What Open 2–4 Tabs in Split View would put together.
            "pickedSplit": browser.pickedSplit?.map { Bench.short($0) } ?? [],
            "canAddPane": browser.canAddPane,
            "most": TabSplit.most,
            "pickedPaired": browser.pickedTabsArePaired,
        ]
    }

    /// Extensions, from the shell. Installing asks as it always does, except
    /// in a test run given `yes` — a real browser can't be made to skip it.
    @available(macOS 15.4, *)
    private func extensionCommand(
        _ verb: String,
        _ request: [String: Any],
        browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        let extensions = Extensions.of(browser.profileID)
        let skip = Store.testing && (request["yes"] as? Bool ?? false)
        switch verb {
        case "extensions":
            answer([
                "started": extensions.started,
                "busy": extensions.busy.sorted(),
                "watching": ExtensionWatch.status(in: extensions.groupWatch),
                "extensions": extensions.installed.map { item -> [String: Any] in
                    let context = extensions.contexts[item.id]
                    let action = context.flatMap { $0.action(for: extensions.activeAdapter(for: $0)) }
                    return [
                        "id": item.id,
                        "name": item.name,
                        "version": item.version,
                        "enabled": item.enabled,
                        "loaded": context != nil,
                        "private": context?.hasAccessToPrivateData ?? false,
                        "failure": extensions.notStarted[item.id] ?? "",
                        "cantDo": context.flatMap { Extensions.cantDo($0.webExtension.manifest) } ?? "",
                        "base": context?.baseURL.absoluteString ?? "",
                        "errors": (context.map(Extensions.errors(of:)) ?? []).map { e in
                            let under = Extensions
                                .errors(in: [e.userInfo[NSUnderlyingErrorKey]].compactMap { $0 } as NSArray).first
                                .map { " ← \($0.text) \($0.userInfo)" } ?? ""
                            return e
                                .text + under +
                                (e.userInfo
                                    .isEmpty ? "" :
                                    " \(e.userInfo.filter { $0.key != NSLocalizedDescriptionKey && $0.key != NSUnderlyingErrorKey })")
                        },
                        "reported": extensions.errors[item.id] ?? [],
                        "action": action?.label ?? "",
                        "badge": action?.badgeText ?? "",
                        "popup": action?.presentsPopup ?? false,
                        "pinned": item.pinned ?? false,
                        "source": item.source ?? "",
                        "held": item.heldUpdate ?? "",
                        // Its commands, with the key each has now (Settings › Shortcuts).
                        "commands": (context?.commands ?? []).map { command -> [String: Any] in
                            [
                                "id": command.id,
                                "key": KeyCombo(activation: command.activationKey, flags: command.modifierFlags)?
                                    .display ?? "",
                            ]
                        },
                    ]
                },
            ])
        case "ext-add":
            guard let text = request["id"] as? String else {
                answer(["error": "ext-add needs an id or link"])
                return
            }
            extensions.install(from: text, confirm: !skip)
            answer(["started": true])
        case "ext-crx":
            // Test runs only: a store package on disk, verified against its id.
            guard Store.testing else {
                answer(["error": "ext-crx only works on a --test run"])
                return
            }
            guard let path = request["path"] as? String,
                  let id = request["id"] as? String,
                  let data = FileManager.default.contents(atPath: path)
            else {
                answer(["error": "ext-crx needs a path and an id"])
                return
            }
            Task {
                await extensions.installForTests(crx: data, id: id)
            }
            answer(["started": true])
        case "ext-fetches":
            // Test runs only: what went through ExtensionFetch — addresses,
            // statuses, cookie names, never a value.
            guard Store.testing else {
                answer(["error": "ext-fetches only works on a --test run"])
                return
            }
            answer(["trace": ExtensionFetch.trace, "on": ExtensionFetch.on])
            if request["clear"] as? Bool == true {
                ExtensionFetch.trace.removeAll()
            }
        case "ext-safari":
            // Settings › Extensions › From Safari apps: what it would list.
            // In a test run, "in" names other folders to look through.
            let places = Store.testing ? (request["in"] as? [String])?
                .map { URL(fileURLWithPath: $0, isDirectory: true) } : nil
            // "add": a folder, added the way its Add button does — the
            // button's own check decides, even for one no longer listed.
            if let add = request["add"] as? String {
                let folder = URL(fileURLWithPath: add, isDirectory: true)
                let item = SafariApps.scan(in: places ?? SafariApps.places).first { $0.folder.path == add }
                    ?? SafariApps.Found(
                        app: "?",
                        appPath: "",
                        name: "?",
                        folder: folder,
                        id: Crx.unpackedID(for: folder)
                    )
                var destination: UUID?
                if Store.testing, let name = request["destination"] as? String {
                    guard let profile = Profiles.shared.list.first(where: { $0.name == name }) else {
                        answer(["error": "no such profile"])
                        return
                    }
                    destination = profile.id
                }
                guard let target = Extensions.importTarget(destination, from: browser.profileID) else {
                    answer(["error": "no such profile"])
                    return
                }
                SafariApps.add(item, to: target, confirm: !skip)
                answer(["adding": item.id])
                return
            }
            answer(["on": SafariApps.on, "found": SafariApps.scan(in: places ?? SafariApps.places).map {
                ["app": $0.app, "name": $0.name, "folder": $0.folder.path, "id": $0.id]
            }])
        case "ext-folder":
            guard let path = request["path"] as? String else {
                answer(["error": "ext-folder needs a path"])
                return
            }
            extensions.installFolder(at: URL(fileURLWithPath: path), confirm: !skip)
            answer(["started": true])
        case "ext-press":
            guard let id = request["id"] as? String else {
                answer(["error": "ext-press needs an id"])
                return
            }
            extensions.press(id)
            answer(["pressed": true])
        case "ext-enable":
            guard let id = request["id"] as? String else {
                answer(["error": "ext-enable needs an id"])
                return
            }
            extensions.setEnabled(id, request["on"] as? Bool ?? true)
            answer(["enabled": request["on"] as? Bool ?? true])
        case "ext-private":
            guard Store.testing else {
                answer(["error": "only in a test run"])
                return
            }
            guard let id = request["id"] as? String, let context = extensions.contexts[id] else {
                answer(["error": "ext-private needs a loaded extension's id"])
                return
            }
            extensions.setPrivate(id, request["on"] as? Bool ?? true)
            answer(["private": context.hasAccessToPrivateData])
        case "ext-sites":
            // Where an extension runs (Settings › Extensions › Runs on): set
            // with "mode" (all, some, click) and "hosts", or "here": true for
            // the right-click's Run on This Site; read without them.
            guard Store.testing else {
                answer(["error": "only in a test run"])
                return
            }
            guard let id = request["id"] as? String, let context = extensions.contexts[id] else {
                answer(["error": "ext-sites needs a loaded extension's id"])
                return
            }
            if let mode = (request["mode"] as? String).flatMap(SiteAccess.Mode.init(rawValue:)) {
                let hosts = (request["hosts"] as? [String])?.compactMap(SiteAccess.host(from:)) ?? extensions
                    .siteAccess(id).hosts
                extensions.setSiteAccess(id, SiteAccess(mode: mode, hosts: hosts))
            }
            if request["here"] as? Bool == true {
                extensions.runHere(id)
            }
            let access = extensions.siteAccess(id)
            let reaches = (request["url"] as? String).flatMap(URL.init(string:)).map { context.hasAccess(to: $0) }
            answer([
                "mode": access.mode.rawValue,
                "hosts": access.hosts,
                "runsHere": extensions.runsHere(id),
                "reaches": reaches.map { $0 as Any } ?? NSNull(),
                "denied": context.deniedPermissionMatchPatterns.keys.map(\.string).sorted(),
                "granted": context.grantedPermissionMatchPatterns.keys.map(\.string).sorted(),
                "clicked": (extensions.clickGrants[id] ?? [:]).values.map(\.host).sorted(),
            ])
        case "capture":
            // Extensions' screen recording: ids given, what is recording, who
            // may, and the last request with its answer.
            answer(ExtensionCapture.shared.state)
        case "capture-stop":
            guard let id = request["id"] as? String else {
                answer(["error": "capture-stop needs an id"])
                return
            }
            ExtensionCapture.shared.stop(id)
            answer(["stopping": id])
        case "ext-answer":
            // In a test run: answer every extension's question yes or no
            // without asking, or go back to asking.
            guard Store.testing else {
                answer(["error": "only in a test run"])
                return
            }
            switch request["answer"] as? String {
            case "yes":
                extensions.answerForTests = true
            case "no":
                extensions.answerForTests = false
            default:
                extensions.answerForTests = nil
            }
            answer(["answer": request["answer"] as? String ?? "ask", "asked": extensions.asked])
        case "ext-check":
            // Test runs only: the store update check, now if it is due. `age`
            // moves the last check and the planned retry that many seconds
            // into the past, as if time had gone by; `base` asks somewhere
            // else (an address that refuses, for a failed check). Answers
            // once the round is over, with what is planned next.
            guard Store.testing else {
                answer(["error": "ext-check only works on a --test run"])
                return
            }
            let settings = extensions.defaults
            if let base = request["base"] as? String {
                Crx.updateBase = base
            }
            if let age = request["age"] as? Double {
                for key in [Extensions.checkedKey, Extensions.retryKey] {
                    if let date = settings.object(forKey: key) as? Date {
                        settings.set(
                            date.addingTimeInterval(-age),
                            forKey: key
                        )
                    }
                }
            }
            let before = extensions.updateRound
            extensions.checkForUpdates()
            let round = extensions.updateRound
            Task { @MainActor in
                await round?.value
                func date(_ key: String) -> Any {
                    (settings.object(forKey: key) as? Date)
                        .map { $0.timeIntervalSinceNow } ?? NSNull()
                }
                answer([
                    "ran": round != nil && round != before,
                    "checkedAgo": (settings.object(forKey: Extensions.checkedKey) as? Date)
                        .map { -$0.timeIntervalSinceNow } ?? NSNull(),
                    "retryIn": date(Extensions.retryKey),
                    "failures": settings.integer(forKey: Extensions.failuresKey),
                    "versions": Dictionary(uniqueKeysWithValues: extensions.installed.map { ($0.id, $0.version) }),
                ])
            }
        case "ext-shot":
            // A picture of the extension's popup, while it is open.
            guard let id = request["id"] as? String,
                  ExtensionPopup.shared.extensionID == id,
                  let web = ExtensionPopup.shared.view,
                  let path = request["path"] as? String
            else {
                answer(["error": "no popup open for that extension"])
                return
            }
            shoot(web, to: URL(fileURLWithPath: path), width: nil, answer)
        case "ext-menu":
            // The list behind the puzzle button, as a picture.
            guard let path = request["path"] as? String, let data = extensionMenuPicture()?.representation(
                using: .png,
                properties: [:]
            ) else {
                answer(["error": "ext-menu needs a path"])
                return
            }
            do {
                try data.write(to: URL(fileURLWithPath: path))
                answer(["saved": path])
            } catch {
                answer(["error": error.localizedDescription])
            }
        case "ext-pin":
            guard let id = request["id"] as? String else {
                answer(["error": "ext-pin needs an id"])
                return
            }
            extensions.setPinned(id, request["on"] as? Bool ?? true)
            answer(["pinned": request["on"] as? Bool ?? true])
        case "ext-reload":
            guard let id = request["id"] as? String else {
                answer(["error": "ext-reload needs an id"])
                return
            }
            extensions.reload(id)
            answer(["reloading": true])
        case "ext-remove":
            guard let id = request["id"] as? String else {
                answer(["error": "ext-remove needs an id"])
                return
            }
            extensions.remove(id)
            answer(["removed": true])
        case "ext-popup":
            // JavaScript in the extension's popup, while it is open.
            guard let id = request["id"] as? String,
                  ExtensionPopup.shared.extensionID == id,
                  let web = ExtensionPopup.shared.view
            else {
                answer(["error": "no popup open for that extension"])
                return
            }
            web.evaluateJavaScript(request["js"] as? String ?? "document.title") { value, error in
                MainActor.assumeIsolated {
                    if let error {
                        answer(["error": error.localizedDescription])
                        return
                    }
                    // Whether the popover is up, and where its window stands
                    // beside the browser's, from their bottom-left corners.
                    let frame = { (w: NSWindow?) in
                        w.map {
                            [
                                Int($0.frame.minX),
                                Int($0.frame.minY),
                                Int($0.frame.width),
                                Int($0.frame.height),
                            ]
                        } ?? []
                    }
                    answer([
                        "value": Bench.plain(value),
                        "up": ExtensionPopup.shared.isUp,
                        "visible": web.window?.isVisible ?? false,
                        "frame": frame(web.window),
                        "browser": frame(browser.window),
                        "placement": ExtensionPopup.shared.placement,
                        "popover": ExtensionPopup.shared.drawn,
                    ])
                }
            }
        case "ext-page":
            // One of the extension's own pages in a bench tab, where `eval`
            // runs with the extension's APIs.
            guard let id = request["id"] as? String, let context = extensions.contexts[id] else {
                answer(["error": "no such extension loaded"])
                return
            }
            let path = (request["path"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let tab = browser.benchOpen(context.baseURL.appendingPathComponent(path))
            house(tab)
            answer(describe(tab))
        default:
            answer(["error": "unknown"])
        }
    }

    /// The tab a request names, among the ones the bench opened itself. The
    /// bench is how this browser is driven while somebody is using it, and
    /// reading, clicking or sleeping in one of their tabs is not part of
    /// that: a script here is meant for tabs marked with the flask. A
    /// SEARCH_PROBE run has nobody's tabs in it, so there any tab answers,
    /// as for `tap` and `select`: a popup a bench page opened with
    /// `window.open` carries no flask and would be out of reach otherwise.
    private func find(_ request: [String: Any], in browser: Browser) -> Tab? {
        guard let ref = (request["id"] as? String)?.lowercased(), !ref.isEmpty else {
            return nil
        }
        // A coding agent's tab is the agent's, and yours: never a script's.
        return browser.tabs
            .first { (Store.testing || $0.bench) && !$0.agent && $0.id.uuidString.lowercased().hasPrefix(ref) }
    }

    /// The tab a request names, or with "little": true the newest small
    /// window's, which is in no row.
    private func page(_ request: [String: Any], in browser: Browser) -> Tab? {
        request["little"] as? Bool == true ? LittleWindow.all.last?.tab : find(request, in: browser)
    }

    private func missing(_ request: [String: Any]) -> [String: Any] {
        ["error": "no tab “\(request["id"] as? String ?? "")” — see tabs"]
    }

    private func describe(_ tab: Tab) -> [String: Any] {
        [
            "id": Bench.short(tab),
            "url": tab.address?.absoluteString ?? "",
            "page": tab.pageAddress?.absoluteString ?? "",
            "internal": tab.page?.url.absoluteString ?? "",
            "title": tab.title,
            "name": tab.name ?? "",
            // The group it is in, by name, whether or not groups are on.
            "group": browser?.group(of: tab).flatMap { id in browser?.tabGroups.first { $0.id == id }?.name } ?? "",
            "loading": tab.loading,
            // The failure up over the page instead of it, "" for none.
            "failure": tab.failure ?? "",
            // Tries made at a page that couldn't be found, and whether
            // another is still to come (DNSRetry).
            "dnsTries": tab.dnsRetry.done,
            "dnsPending": tab.dnsRetry.pending,
            "hollow": tab.hollow,
            "view": tab.built?.url?.absoluteString ?? "",
            "bench": tab.bench,
            "active": tab.id == browser?.activeID,
            // Where the page is, as its tab would say it at rest, and whether
            // it says it now: the setting on, the tab you're on, not edited
            // (see AtRest.swift).
            "atRest": AtRest.of(tab.restAddress)?.text ?? "",
            "atRestShown": browser.map {
                tab.id == $0.activeID && $0.editingTab != tab.id && AtRest.said(
                    tab.restAddress,
                    always: $0.prefs.showsAddress
                ) != nil
            } ?? false,
            "asleep": tab.asleep,
            "shy": tab.shy,
            "noisy": tab.noisy,
            "stilled": tab.stilled,
            "muted": tab.muted,
            // The camera and the microphone the page has: "none", "active"
            // or "muted" (CaptureSign.swift).
            "camera": Bench.said(tab.capture.camera),
            "microphone": Bench.said(tab.capture.microphone),
            // Darkened by Search, as the page last said, and what the page
            // was seen to be: dark by itself, light, or not looked at (see
            // Dusk.swift).
            "dusked": tab.dusked,
            "duskNative": tab.duskNative.map { $0 ? "dark" : "light" } ?? "",
            "extensions": {
                if #available(macOS 15.4, *) {
                    return tab.carriesExtensions
                } else {
                    return false
                }
            }(),
            // The page's WebKit process, for measuring what it holds.
            "process": tab.built.flatMap { $0.value(forKey: "_webProcessIdentifier") as? Int } ?? 0,
            // The icon it wears, as one averaged colour: enough to tell a
            // test's plain squares apart. "" for none.
            "icon": tab.icon.map(Bench.colour) ?? "",
        ]
    }

    private static func colour(_ image: NSImage) -> String {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 1,
            pixelsHigh: 1,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return ""
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 1, height: 1))
        NSGraphicsContext.restoreGraphicsState()
        guard let c = rep.colorAt(x: 0, y: 0) else {
            return ""
        }
        return String(
            format: "%02x%02x%02x",
            Int(c.redComponent * 255),
            Int(c.greenComponent * 255),
            Int(c.blueComponent * 255)
        )
    }

    /// What is left of TEXT laid out WIDTH wide, cut at the end or in the
    /// middle with a "…" as a one-line Text is: all of it if it fits, else
    /// as many letters as fit beside the "…", else the "…" alone, else
    /// nothing. Close to SwiftUI's own, which says nothing of what it cut.
    static func cut(_ text: String, to width: CGFloat, size: CGFloat, medium: Bool, middle: Bool) -> String {
        let font = NSFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
        let fits = { (line: String) in (line as NSString).size(withAttributes: [.font: font]).width <= width + 0.5 }
        if fits(text) {
            return text
        }
        let letters = Array(text)
        for kept in stride(from: letters.count - 1, through: 1, by: -1) {
            let head = middle ? (kept + 1) / 2 : kept
            let line = String(letters[..<head]) + "…" + String(letters[(letters.count - (kept - head))...])
            if fits(line) {
                return line
            }
        }
        return fits("…") ? "…" : ""
    }

    static func short(_ tab: Tab) -> String {
        String(tab.id.uuidString.prefix(8)).lowercased()
    }

    /// The address field, wherever it is in the window.
    static func addressField(in view: NSView?) -> NSTextField? {
        guard let view else {
            return nil
        }
        if let field = view as? NSTextField, field.delegate is AddressField.Coordinator {
            return field
        }
        for sub in view.subviews {
            if let found = addressField(in: sub) {
                return found
            }
        }
        return nil
    }

    /// Milliseconds from `start` to the run loop's next rest — after every
    /// observer that runs before it sleeps, Core Animation's commit included.
    static func whenResting(since start: CFTimeInterval, _ then: @escaping @MainActor (Double) -> Void) {
        var observer: CFRunLoopObserver?
        observer = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            false,
            CFIndex.max
        ) { _, _ in
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
            let rested = (CACurrentMediaTime() - start) * 1000
            MainActor.assumeIsolated { then(rested) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// Once the page has stopped loading, or the time is up.
    private func wait(for tab: Tab, until limit: Date, _ answer: @escaping ([String: Any]) -> Void) {
        if !tab.loading, tab.address != nil, tab.failure == nil || true {
            // A beat for the document's own scripts to settle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self else {
                    return
                }
                var out = describe(tab)
                if let failure = tab.failure {
                    out["failure"] = failure
                }
                answer(out)
            }
            return
        }
        guard Date() < limit else {
            var out = describe(tab)
            out["timeout"] = true
            answer(out)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.wait(for: tab, until: limit, answer)
        }
    }

    // MARK: - the room off screen

    /// Shared with coding agents (PageRoom, in PageHands.swift).
    private var room: NSWindow? {
        PageRoom.shared.window
    }

    /// A capture state as the bench says it.
    static func said(_ state: WKMediaCaptureState) -> String {
        switch state {
        case .active:
            return "active"
        case .muted:
            return "muted"
        default:
            return "none"
        }
    }

    // MARK: - nothing on a screen

    /// Set once `pages on` has shown a hidden probe again, so WebKit paints
    /// its pages: from then on the app is no longer hidden, and a window
    /// ordered in would come onto the screen.
    static var pagesShown = false
    /// Windows a test run let onto a screen. Every answer names them from
    /// then on, and ./bench fails: a test must never show a window there.
    private(set) static var caught: [String] = []
    private static var watching: [NSObjectProtocol] = []

    static func onScreen(_ window: NSWindow) -> Bool {
        NSScreen.screens.contains { $0.frame.intersects(window.frame) }
    }

    /// A window about to be ordered in during a test run with pages shown
    /// (Windows.open, Windows.show): the app hidden again first, so it
    /// waits unseen. Moving it off the screen isn't enough — AppKit pulls a
    /// titled window back onto one as it comes in. `pages on` again puts
    /// every window away before it shows the app.
    static func keepOff(_ window: NSWindow) {
        guard Store.testing, pagesShown else {
            return
        }
        NSApp.hide(nil)
        pagesShown = false
    }

    /// Any other window that comes onto a screen in a test run — a sheet, a
    /// panel, one made by a path nobody thought of: taken off at once and
    /// named in every answer.
    static func watchScreens() {
        guard watching.isEmpty else {
            return
        }
        // The app itself shown or brought forward by anything but `pages on`
        // (which never activates it): hidden again at once.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didUnhideNotification] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    if note.name == NSApplication.didUnhideNotification, pagesShown {
                        return
                    }
                    caught
                        .append(
                            "the app \(note.name == NSApplication.didUnhideNotification ? "shown" : "brought forward")"
                        )
                    NSApp.hide(nil)
                    pagesShown = false
                }
            })
        }
        watching.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: nil,
            queue: .main
        ) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow,
                      window.isVisible,
                      window.occlusionState.contains(.visible),
                      onScreen(window) else {
                    return
                }
                caught.append("\(type(of: window)) “\(window.title)” at \(NSStringFromRect(window.frame))")
                NSApp.hide(nil)
                pagesShown = false
            }
        })
    }
    /// The watch over, with the bench that started it: in a unit test run a
    /// test that opens the bench for a moment (LauncherTests) left it on, and
    /// every later test's window coming onto a screen hid the whole app, its
    /// windows no longer visible (NoWindowsTests, in full runs only).
    static func unwatchScreens() {
        watching.forEach(NotificationCenter.default.removeObserver)
        watching.removeAll()
    }
    /// Where `film float` lends the tab's stage, off every screen.
    private var hall: NSWindow?

    /// A page nobody is looking at has to be somewhere to be laid out at all.
    /// The stage takes it back the moment you pick its tab, and it comes
    /// here again when the bench next needs it.
    private func house(_ tab: Tab) {
        PageRoom.shared.house(tab)
    }

    /// The last page `ai read` read, for `ai check`.
    static var aiRead: AIPage.Read?

    private func makeRoom() -> NSWindow {
        PageRoom.shared.made()
    }

    private func shoot(_ tab: Tab, to file: URL, width: Double?, _ answer: @escaping ([String: Any]) -> Void) {
        shoot(tab.web, to: file, width: width, answer)
    }

    private func shoot(_ web: WKWebView, to file: URL, width: Double?, _ answer: @escaping ([String: Any]) -> Void) {
        PageHands.snapshot(web, width: width) { result in
            switch result {
            case .failure(let error):
                answer(["error": error.localizedDescription])
            case .success(let rep):
                guard let png = rep.representation(using: .png, properties: [:]) else {
                    answer(["error": "no picture"])
                    return
                }
                do {
                    try png.write(to: file)
                    answer(["path": file.path, "width": rep.pixelsWide, "height": rep.pixelsHigh])
                } catch {
                    answer(["error": error.localizedDescription])
                }
            }
        }
    }

    // MARK: - page-side helpers

    /// A JavaScript value the way JSON can carry it.
    private static func plain(_ value: Any?) -> Any {
        guard let value else {
            return NSNull()
        }
        if JSONSerialization.isValidJSONObject(["v": value]) {
            return value
        }
        return String(describing: value)
    }

    /// Where an element's middle is, in the page's own points, scrolled
    /// into view first. A selector, or `text=…` for a button or link by its
    /// words.
    private static func locate(_ selector: String) -> String {
        let sel = (try? JSONSerialization.data(withJSONObject: [selector]))
            .flatMap { String(data: $0, encoding: .utf8) }.map { String($0.dropFirst().dropLast()) } ?? "\"\""
        return """
        (function () {
          var s = \(sel), el = null;
          if (s.indexOf('text=') === 0) {
            var want = s.slice(5).trim().toLowerCase();
            el = Array.prototype.find.call(document.querySelectorAll('button, a, [role=button], input[type=submit]'), function (e) {
              return ((e.innerText || e.value || '').trim().toLowerCase()) === want;
            }) || null;
          } else {
            el = document.querySelector(s);
          }
          if (!el) return null;
          el.scrollIntoView({ block: 'center', inline: 'nearest' });
          var r = el.getBoundingClientRect();
          return [r.left + r.width / 2, r.top + r.height / 2];
        })()
        """
    }

    /// Click, type into, or submit the element a selector names. Typing goes
    /// through the field's own setter and fires the events a keystroke
    /// would, the same as the password filler, so frameworks notice.
    private static func act(_ verb: String, selector: String, text: String) -> String {
        let sel = (try? JSONSerialization.data(withJSONObject: [selector]))
            .flatMap { String(data: $0, encoding: .utf8) }.map { String($0.dropFirst().dropLast()) } ?? "\"\""
        let txt = (try? JSONSerialization.data(withJSONObject: [text])).flatMap { String(data: $0, encoding: .utf8) }
            .map { String($0.dropFirst().dropLast()) } ?? "\"\""
        return """
        (function () {
          var el = document.querySelector(\(sel));
          if (!el) return 'nothing matches ' + \(sel);
          if (el.scrollIntoView) el.scrollIntoView({ block: 'center', inline: 'nearest' });
          var verb = '\(verb)';
          if (verb === 'click') { el.focus && el.focus(); el.click(); return 'ok'; }
          if (verb === 'submit') {
            var form = el.tagName === 'FORM' ? el : el.form || el.closest('form');
            if (!form) return 'no form around ' + \(sel);
            if (form.requestSubmit) form.requestSubmit(); else form.submit();
            return 'ok';
          }
          el.focus && el.focus();
          var value = \(txt);
          if (el.isContentEditable) {
            el.textContent = value;
            el.dispatchEvent(new InputEvent('input', { bubbles: true, data: value, inputType: 'insertText' }));
            return 'ok';
          }
          var proto = el.tagName === 'TEXTAREA' ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype;
          var setter = Object.getOwnPropertyDescriptor(proto, 'value');
          if (setter && setter.set) setter.set.call(el, value); else el.value = value;
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          return 'ok';
        })();
        """
    }
}

/// The pages' frames as they change, for the bench's `layouts`: one entry per
/// change, the first being where they were.
@MainActor
private final class LayoutRecord {
    weak var browser: Browser?
    private(set) var seen: [[String: Any]] = []
    private var last: [String: [Int]]?
    private let began = CACurrentMediaTime()
    private var timer: Timer?
    private var observer: CFRunLoopObserver?

    init(browser: Browser) {
        self.browser = browser
    }

    func look() {
        guard let browser, let window = browser.window else {
            return
        }
        var now: [String: [Int]] = [:]
        for tab in browser.tabs {
            guard let web = tab.built, web.window === window, !web.isHiddenOrHasHiddenAncestor else {
                continue
            }
            let r = web.convert(web.bounds, to: nil)
            now[Bench.short(tab)] = [
                Int(r.minX.rounded()),
                Int((window.frame.height - r.maxY).rounded()),
                Int(r.width.rounded()),
                Int(r.height.rounded()),
            ]
        }
        guard now != last else {
            return
        }
        last = now
        seen.append(["ms": Int((CACurrentMediaTime() - began) * 1000), "pages": now])
    }

    func start() {
        let timer = Timer(timeInterval: 0.004, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // After everything else in the turn, Core Animation's commit included.
        let observer = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            true,
            CFIndex.max
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.look() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    func stop() {
        look()
        timer?.invalidate()
        if let observer {
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }
}

extension Bench {
    /// How far the column's rows are scrolled, if they scroll.
    @MainActor static func columnOffset(_ browser: Browser) -> Double? {
        guard let window = browser.window,
              let frame = window.contentView?.superview,
              browser.prefs.sidebar else {
            return nil
        }
        let width = Double(browser.prefs.columnWidth), whole = Double(window.frame.width)
        let onRight = browser.prefs.sidePosition == .right
        func scrolls(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
        }
        let column = scrolls(in: frame).first { view in
            let rect = view.convert(view.bounds, to: nil)
            return rect.height > 60 && Double(rect.width) <= width + 1
                && (onRight ? Double(rect.minX) >= whole - width - 1 : Double(rect.maxX) <= width + 1)
        }
        return column.map { Double($0.contentView.bounds.minY) }
    }

    /// Each pass of the main run loop for `seconds`, from waking to going
    /// back to sleep: when it started after `start`, how long it took and
    /// the rows built in it ("spacetime", "swipetime"). The passes are
    /// handed over when the time is up and the call given is made.
    @MainActor static func timePasses(
        for seconds: Double,
        from start: CFAbsoluteTime,
        watching browser: Browser? = nil
    )
        -> (@escaping ([[String: Any]]) -> Void) -> Void {
        var passes: [[String: Any]] = []
        var woke: CFAbsoluteTime = 0
        var rows = 0
        Bench.bodies = [:]
        let wake = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.afterWaiting.rawValue,
            true,
            CFIndex.min
        ) { _, _ in
            woke = CFAbsoluteTimeGetCurrent()
        }
        let sleep = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            true,
            CFIndex.max
        ) { _, _ in
            let now = CFAbsoluteTimeGetCurrent()
            let began = woke > 0 ? woke : start
            let built = Bench.bodies["row", default: 0]
            var pass: [String: Any] = [
                "at": ((began - start) * 1000).rounded(),
                "ms": ((now - began) * 10000).rounded() / 10,
                "rows": built - rows,
            ]
            // Where the column's scroll stands as the pass ends: a jump shows.
            if let browser, let offset = Bench.columnOffset(browser) {
                pass["offset"] = offset
            }
            // Whether the column's own rows are the ones on show, not the map's.
            if let browser {
                pass["shown"] = browser.spaceSwipe == 0
            }
            // The space the column has taken by the end of the pass.
            if let browser {
                pass["space"] = browser.space.name
            }
            passes.append(pass)
            rows = built
            woke = 0
        }
        let observers = [wake, sleep].compactMap { $0 }
        for observer in observers {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        let ends = Date().addingTimeInterval(seconds)
        return { finish in
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, ends.timeIntervalSinceNow)) {
                for observer in observers {
                    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
                }
                finish(passes)
            }
        }
    }
}

/// Each pass of the main run loop, from waking to going back to sleep, in
/// milliseconds: the ones that carried a pointer move ("hoversweep") apart
/// from the rest (timers, animation, anything else).
final class LoopClock: @unchecked Sendable {
    private(set) var marked: [Double] = []
    private(set) var unmarked: [Double] = []
    private var woke: CFAbsoluteTime = 0
    private var carrying = false
    private var observers: [CFRunLoopObserver] = []

    func mark() {
        carrying = true
    }

    func start() {
        // First to hear the loop wake, last to hear it sleep: after Core
        // Animation's commit, which is where SwiftUI's update lands.
        let wake = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.afterWaiting.rawValue,
            true,
            CFIndex.min
        ) { [unowned self] _, _ in
            woke = CFAbsoluteTimeGetCurrent()
        }
        let sleep = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            true,
            CFIndex.max
        ) { [unowned self] _, _ in
            guard woke > 0 else {
                return
            }
            let ms = (CFAbsoluteTimeGetCurrent() - woke) * 1000
            if carrying {
                marked.append(ms)
            } else {
                unmarked.append(ms)
            }
            carrying = false
            woke = 0
        }
        for observer in [wake, sleep].compactMap({ $0 }) {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            observers.append(observer)
        }
    }

    func stop() {
        for observer in observers {
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        observers = []
    }

    static func summary(_ values: [Double]) -> [String: Double] {
        guard !values.isEmpty else {
            return ["count": 0]
        }
        let sorted = values.sorted()
        func at(_ q: Double) -> Double {
            sorted[min(sorted.count - 1, Int(q * Double(sorted.count)))]
        }
        return [
            "count": Double(sorted.count),
            "p50": at(0.5),
            "p95": at(0.95),
            "max": sorted.last!,
            "total": sorted.reduce(0, +),
        ]
    }
}

/// Apple's helper, stood in for in a test run (bench `appleoffer`): it starts,
/// counts that it did, and never answers, so a pairing begun from the offer
/// waits for a code that never comes. Apple's own is never run from a test.
final class StandInLink: AppleLink {
    var onMessage: (([String: Any]) -> Void)?
    var onEnd: (() -> Void)?
    private(set) var starts = 0
    func start() throws {
        starts += 1
    }
    func send(_ message: [String: Any]) throws {}
    func stop() {}
}
