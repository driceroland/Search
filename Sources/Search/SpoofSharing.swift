import AppKit
import WebKit

/// Spoof Mode's screen sharing (ported from oasis): getDisplayMedia on a
/// spoofed HTTPS page shares this tab's own page — no browser controls, no
/// other tabs — or an entire display, and tells the website it is a full
/// screen or a single tab, whichever the share sheet says. Frames go to the
/// page as images it draws into a canvas stream. While the pointer is off
/// the shared page, the stream shows it parked ~1 cm inside the edge it left
/// through, and returning continues from there.
@MainActor
final class SpoofSharing: NSObject {
    static let name = "oasisWindowShare"

    static let source = """
        if (w.HTMLCanvasElement.prototype.captureStream) {
          // Scope the metadata to tracks produced by this bridge. Prototype calls
          // and native MediaStream.clone() must see the same identity as direct calls.
          // Tracks outlive a settings change, so their records live on the window.
          if (!Object.hasOwn(w, '__oasisSharedTracks'))
            Object.defineProperty(w, '__oasisSharedTracks', { value: new WeakMap(), configurable: true });
          const sharedTracks = w.__oasisSharedTracks;
          const trackProto = w.MediaStreamTrack.prototype;
          const nativeSettings = trackProto.getSettings;
          const nativeCapabilities = trackProto.getCapabilities;
          const nativeConstraints = trackProto.getConstraints;
          const nativeClone = trackProto.clone;
          const nativeStop = trackProto.stop;
          const nativeStreamClone = w.MediaStream.prototype.clone;
          const nativeLabel = Object.getOwnPropertyDescriptor(trackProto, 'label');
          patch(trackProto, 'getSettings', { writable: true, value: function getSettings() {
            const settings = nativeSettings.call(this), sharing = sharedTracks.get(this);
            return sharing ? {...settings, ...sharing.settings} : settings;
          }});
          patch(trackProto, 'getCapabilities', { writable: true, value: function getCapabilities() {
            const capabilities = nativeCapabilities.call(this), sharing = sharedTracks.get(this);
            return sharing ? {...capabilities, displaySurface: sharing.settings.displaySurface, logicalSurface: true,
              cursor: ['always'], deviceId: sharing.settings.deviceId} : capabilities;
          }});
          patch(trackProto, 'getConstraints', { writable: true, value: function getConstraints() {
            const constraints = nativeConstraints.call(this), sharing = sharedTracks.get(this);
            return sharing ? {...constraints, displaySurface: sharing.settings.displaySurface,
              logicalSurface: true, cursor: 'always'} : constraints;
          }});
          if (nativeLabel?.get) patch(trackProto, 'label', { get: function() {
            return sharedTracks.get(this)?.label ?? nativeLabel.get.call(this);
          }});
          patch(trackProto, 'clone', { writable: true, value: function clone() {
            const result = nativeClone.call(this), sharing = sharedTracks.get(this);
            if (sharing) sharing.add(result);
            return result;
          }});
          // Native MediaStream.clone() does not call JavaScript track.clone().
          patch(w.MediaStream.prototype, 'clone', { writable: true, value: function clone() {
            const tracks = this.getTracks();
            return tracks.some(track => sharedTracks.has(track))
              ? new w.MediaStream(tracks.map(track => track.clone())) : nativeStreamClone.call(this);
          }});
          patch(trackProto, 'stop', { writable: true, value: function stop() {
            nativeStop.call(this);
            const sharing = sharedTracks.get(this);
            if (sharing) {
              sharing.tracks.delete(this);
              if (!sharing.tracks.size) sharing.finish();
            }
          }});
          let mediaDevices = w.navigator.mediaDevices;
          if (!mediaDevices) {
            mediaDevices = {};
            patch(w.navigator, 'mediaDevices', { get: () => mediaDevices });
          }
          const nativeSupportedConstraints = mediaDevices.getSupportedConstraints;
          patch(mediaDevices, 'getSupportedConstraints', { writable: true, value: function getSupportedConstraints() {
            return {...nativeSupportedConstraints?.call(this), displaySurface: true, logicalSurface: true, cursor: true};
          }});
          patch(mediaDevices, 'getDisplayMedia', { writable: true, value: async function getDisplayMedia(options = {}) {
            if (!w.isSecureContext || w !== w.top)
              throw new w.DOMException('Tab sharing requires an HTTPS top-level page.', 'NotAllowedError');
            if (options.video === false)
              throw new w.TypeError('Tab sharing requires a video track.');
            if (!w.navigator.userActivation?.isActive)
              throw new w.DOMException('Start tab sharing with a click.', 'InvalidStateError');
            const bridge = w.webkit?.messageHandlers?.oasisWindowShare;
            if (!bridge) throw new w.DOMException('Tab sharing is unavailable.', 'NotSupportedError');
            let info;
            try { info = await bridge.postMessage({action: 'begin'}); }
            catch (error) { throw new w.DOMException(String(error), 'NotAllowedError'); }
            const canvas = d.createElement('canvas');
            canvas.width = info.width; canvas.height = info.height;
            const context = canvas.getContext('2d');
            let stream, track, timer, stopped = false;
            const tracks = new Set();
            const finish = () => {
              if (stopped) return;
              stopped = true;
              w.clearTimeout(timer);
              sharingStops.delete(info.token);
              for (const activeTrack of tracks) {
                nativeStop.call(activeTrack);
                activeTrack.dispatchEvent(new w.Event('ended'));
              }
              tracks.clear();
              bridge.postMessage({action: 'end', token: info.token}).catch(() => {});
              canvas.width = canvas.height = 0;
            };
            sharingStops.set(info.token, finish);
            let cursorImage = null, cursorURL = '';
            let cachedImage = null, cachedCursor = null, cachedCrop = null;
            // A frame can carry the fraction of it the page occupies; draw only that part.
            const drawFrame = () => {
              const [width, height] = cachedCrop ?? [1, 1];
              if (width >= 0.999 && height >= 0.999) {
                context.drawImage(cachedImage, 0, 0, canvas.width, canvas.height);
              } else {
                context.drawImage(cachedImage, 0, 0, cachedImage.naturalWidth * width, cachedImage.naturalHeight * height,
                                  0, 0, canvas.width, canvas.height);
              }
            };
            const drawCursor = () => {
              if (cachedCursor && cursorImage && !stopped) {
                context.drawImage(cursorImage, cachedCursor.x, cachedCursor.y, cachedCursor.width, cachedCursor.height);
              }
            };
            const paint = async () => {
              const frame = await bridge.postMessage({action: 'frame', token: info.token});
              if (stopped) return false;
              if (frame?.ended) { finish(); return false; }
              // WebKit or Chromium can temporarily have no new frame.
              // Keep the canvas's last image and retry smoothly.
              if (frame?.retry) {
                if (cachedImage && !stopped) {
                  drawFrame();
                  drawCursor();
                  return true;
                }
                return false;
              }
              if (frame?.same) {
                if (cachedImage && !stopped) drawFrame();
              } else {
                const image = new w.Image();
                image.src = typeof frame === 'string' ? frame : frame.image;
                await image.decode();
                if (stopped) return false;
                cachedImage = image;
                cachedCrop = Array.isArray(frame?.crop) ? frame.crop : null;
                drawFrame();
              }
              // Overlay cursor; without one (cursor containment off and the
              // pointer outside the page) nothing is drawn.
              cachedCursor = frame?.cursor ?? (typeof frame === 'string' ? cachedCursor : null);
              if (cachedCursor && cachedCursor.image !== cursorURL) {
                cursorImage = new w.Image(); cursorImage.src = cachedCursor.image;
                await cursorImage.decode(); cursorURL = cachedCursor.image;
              }
              drawCursor();
              return !stopped;
            };
            try {
              if (!await paint()) throw new w.DOMException('The initial tab frame is unavailable.', 'AbortError');
              if (stopped) throw new w.DOMException('Tab sharing has ended.', 'AbortError');
              stream = canvas.captureStream(60);
              track = stream.getVideoTracks()[0];
              // Spoof Mode reports the share as the surface chosen in the share sheet.
              const surface = info.surface === 'browser' ? 'browser' : 'monitor';
              const sharing = {
                tracks, finish,
                label: surface === 'browser'
                  ? 'web-contents-media-stream://' + Math.floor(Math.random() * 900 + 100) + ':' + Math.floor(Math.random() * 9 + 1)
                  : 'screen:0:0',
                settings: {displaySurface: surface, logicalSurface: true, cursor: 'always',
                  deviceId: w.crypto.randomUUID(), screenPixelRatio: w.devicePixelRatio || 1},
                add(value) { tracks.add(value); sharedTracks.set(value, sharing); }
              };
              sharing.add(track);
              const targetInterval = 1000 / 60;
              const next = async () => {
                const start = w.performance?.now ? w.performance.now() : Date.now();
                try { await paint(); }
                catch (_) { /* A transient bridge/capture/decode error must not end the stream. */ }
                if (!stopped) {
                  const now = w.performance?.now ? w.performance.now() : Date.now();
                  const elapsed = now - start;
                  const delay = Math.max(0, targetInterval - elapsed);
                  timer = w.setTimeout(next, delay);
                }
              };
              timer = w.setTimeout(next, 0);
              return stream;
            } catch (error) { finish(); throw error; }
          }});
        }
        """

    weak var owner: SpoofTab?
    private var webView: WKWebView? { owner?.tab?.built }
    private var generation = UUID()
    private var token: String?
    var isSharing: Bool { token != nil }
    /// Use the display at consent for the whole share, even if the browser
    /// window moves to another display or the display mode changes.
    private(set) var lockedDisplay: SpoofLock.Display?
    private var source: WebViewCaptureSource?
    private var display: DisplayCapture?
    private var deliveredSequence = -1
    private var surface = "monitor"
    private var statusItem: NSStatusItem?
    private var busy = false
    private var requesting = false
    private var activity: WindowCaptureActivity?

    private var enabled: Bool {
        guard let tab = owner?.tab else { return false }
        let store = SpoofStore.shared
        return store.settings.screenshare && store.applies(to: tab.built?.url ?? tab.pageAddress)
    }

    @objc func stop() {
        generation = UUID()
        let endingActivity = activity
        activity = nil
        if let token, let webView {
            // Stop the page's MediaStream before restoring its idle policy.
            webView.evaluateJavaScript("window['\(SpoofMode.stateKey)']?.stopSharing?.('\(token)'); true;") { _, _ in
                endingActivity?.end()
            }
        } else {
            endingActivity?.end()
        }
        token = nil
        (webView as? PageView)?.sharingPage = false
        if lockedDisplay != nil {
            lockedDisplay = nil
            owner?.shareChanged()
        }
        source?.close()
        source = nil
        display?.stop()
        display = nil
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    func close() { stop() }

    /// Search is about to put the page back on screen.
    func prepareForDisplay() { source?.prepareForDisplay() }

    fileprivate func receive(_ message: WKScriptMessage) async throws -> Any {
        guard enabled, message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.protocol == "https",
              let body = message.body as? [String: String], let action = body["action"],
              let webView, message.webView === webView else {
            throw ShareError.message("Sharing requires an HTTPS top-level page with Spoof Mode on.")
        }
        let host = message.frameInfo.securityOrigin.host
        if action == "begin" {
            guard !requesting, token == nil, let window = webView.window,
                  window.attachedSheet == nil else {
                throw ShareError.message("Sharing is already active or a dialog is open.")
            }
            requesting = true
            defer { requesting = false }
            let requestGeneration = generation
            guard let choice = await ShareConsent.ask(host: host, window: window, reportAs: true, offersScreens: true),
                  enabled, generation == requestGeneration else {
                throw ShareError.message("Sharing was cancelled.")
            }
            surface = choice.surface
            // The fullscreen lock, while the share lasts: the page laid out
            // at the display's size, and a moment for it to be drawn so.
            lockedDisplay = SpoofLock.display(for: window)
            owner?.shareChanged()
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard enabled, generation == requestGeneration else {
                stop()
                throw ShareError.message("Sharing was cancelled.")
            }
            if let id = choice.display {
                let capture: DisplayCapture
                do { capture = try await DisplayCapture.start(displayID: id) }
                catch { stop(); throw ShareError.message(error.localizedDescription) }
                guard generation == requestGeneration, token == nil else {
                    capture.stop()
                    throw ShareError.message("Sharing was cancelled.")
                }
                display = capture
                deliveredSequence = -1
                for _ in 0..<300 where capture.current.frame == nil {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                guard capture.current.frame != nil, generation == requestGeneration else {
                    stop()
                    throw ShareError.message(capture.current.failure ?? "The screen did not produce a frame.")
                }
                return begin(host: host, title: "Sharing screen with \(host)",
                             width: Int(capture.size.width), height: Int(capture.size.height))
            }
            let source: WebViewCaptureSource
            do {
                source = try WebViewCaptureSource(webView: webView) { [weak self] web, rect in
                    self?.cursor(web, rect)
                }
            } catch { stop(); throw error }
            self.source = source
            return begin(host: host, title: "Sharing tab with \(host)",
                         width: source.framing.width, height: source.framing.height)
        }
        if action == "frame", token == nil || body["token"] != token { return ["ended": true] }
        guard let token, body["token"] == token else { throw ShareError.message("Sharing has ended.") }
        if action == "end" { stop(); return true }
        guard action == "frame" else { throw ShareError.message("Unknown request.") }
        if let display {
            let current = display.current
            if let failure = current.failure, current.frame == nil { throw ShareError.message(failure) }
            guard let frame = current.frame, current.sequence != deliveredSequence else { return ["same": true] }
            deliveredSequence = current.sequence
            return frame
        }
        guard let source else { throw ShareError.message("A tab frame is not available.") }
        if busy { return ["retry": true] }
        busy = true
        defer { busy = false }
        let image: CGImage
        do {
            image = try await source.frame()
        } catch {
            guard self.token == token, enabled else { return ["ended": true] }
            return ["retry": true]
        }
        guard self.token == token, enabled else { throw ShareError.message("Sharing has ended.") }
        let encoded = await Task.detached(priority: .high) {
            guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.75]) else {
                return nil as String?
            }
            return "data:image/jpeg;base64," + data.base64EncodedString()
        }.value
        guard self.token == token, enabled else { throw ShareError.message("Sharing has ended.") }
        guard let encoded else { throw ShareError.message("The tab frame could not be encoded.") }
        return encoded
    }

    private func begin(host: String, title: String, width: Int, height: Int) -> [String: Any] {
        if let webView { activity = WindowCaptureActivity(preferences: webView.configuration.preferences) }
        let token = UUID().uuidString
        self.token = token
        // Kept drawing while another tab is in front (StageView.onCall).
        if display == nil { (webView as? PageView)?.sharingPage = true }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Sharing"
        item.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Sharing")
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        let heading = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        let stopItem = menu.addItem(withTitle: "Stop Sharing", action: #selector(stop), keyEquivalent: "")
        stopItem.target = self
        item.menu = menu
        statusItem = item
        return ["token": token, "width": width, "height": height, "surface": surface]
    }

    // MARK: - the pointer in a shared tab

    /// Distance from the edge where the pointer is parked (~1 cm), as in Prism.
    private static let parkingMargin: CGFloat = 38
    private var lastCursor: WebViewCaptureCursor?
    private var lastInsideScreenPoint: CGPoint?
    private var away = false

    /// The pointer to draw into this frame: the real one over the page, the
    /// parked one while it is away (with containment on), or none.
    private func cursor(_ webView: WKWebView, _ rect: CGRect) -> WebViewCaptureCursor? {
        let containment = SpoofStore.shared.settings.screenshareCursor
        var exit: CGPoint?
        var inside = false
        if let window = webView.window, window.isVisible, window.isOnActiveSpace, !window.isMiniaturized,
           !webView.isHiddenOrHasHiddenAncestor, !FullScreenSettle.settling(window) {
            let mouse = NSEvent.mouseLocation
            let point = webView.convert(window.convertPoint(fromScreen: mouse), from: nil)
            let local = CGPoint(x: point.x - rect.minX, y: webView.isFlipped ? point.y - rect.minY : rect.maxY - point.y)
            exit = local
            let topmost = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0)
            let ours = topmost == window.windowNumber || window.childWindows?.contains { $0.windowNumber == topmost } == true
            if NSApp.isActive, window.isKeyWindow, window.attachedSheet == nil, ours,
               rect.contains(point), webView.visibleRect.contains(point), let root = window.contentView {
                let rootPoint = root.superview?.convert(point, from: webView) ?? webView.convert(point, to: nil)
                if let hit = root.hitTest(rootPoint), hit === webView || hit.isDescendant(of: webView) { inside = true }
            }
            if inside, away, containment, let last = lastInsideScreenPoint, let primary = NSScreen.screens.first {
                // Coming back: continue from where the stream last showed it.
                away = false
                CGWarpMouseCursorPosition(CGPoint(x: last.x, y: primary.frame.maxY - last.y))
                return lastCursor
            }
            if inside {
                away = false
                lastInsideScreenPoint = mouse
                let pointer = NSCursor.current
                guard let image = pointer.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return lastCursor }
                lastCursor = WebViewCaptureCursor(image: image, position: local, hotSpot: pointer.hotSpot, size: pointer.image.size)
                return lastCursor
            }
        }
        guard containment else { away = true; lastCursor = nil; return nil }
        if !away { park(exit: exit, rect: rect, webView: webView) }
        away = true
        return lastCursor
    }

    private func park(exit: CGPoint?, rect: CGRect, webView: WKWebView) {
        let width = rect.width, height = rect.height
        let margin = min(Self.parkingMargin, width / 2, height / 2)
        var origin = lastCursor?.position ?? CGPoint(x: width / 2, y: height / 2)
        var edge = ""
        if let exit {
            let overshoot = [("left", -exit.x), ("right", exit.x - width), ("top", -exit.y), ("bottom", exit.y - height)]
                .max { $0.1 < $1.1 }!
            if overshoot.1 >= 0 { edge = overshoot.0; origin = exit }
        }
        let x = min(max(origin.x, 0), width), y = min(max(origin.y, 0), height)
        if edge.isEmpty {
            edge = [("left", x), ("right", width - x), ("top", y), ("bottom", height - y)].min { $0.1 < $1.1 }!.0
        }
        let cx = min(max(x, margin), width - margin), cy = min(max(y, margin), height - margin)
        let parked: CGPoint
        switch edge {
        case "left": parked = CGPoint(x: margin, y: cy)
        case "right": parked = CGPoint(x: width - margin, y: cy)
        case "top": parked = CGPoint(x: cx, y: margin)
        default: parked = CGPoint(x: cx, y: height - margin)
        }
        let arrow = NSCursor.arrow
        if let last = lastCursor {
            lastCursor = WebViewCaptureCursor(image: last.image, position: parked, hotSpot: last.hotSpot, size: last.size)
        } else if let image = arrow.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            lastCursor = WebViewCaptureCursor(image: image, position: parked, hotSpot: arrow.hotSpot, size: arrow.image.size)
        }
        if let window = webView.window {
            let viewPoint = CGPoint(x: rect.minX + parked.x, y: webView.isFlipped ? rect.minY + parked.y : rect.maxY - parked.y)
            lastInsideScreenPoint = window.convertPoint(toScreen: webView.convert(viewPoint, to: nil))
        }
    }

    private enum ShareError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): text }
        }
    }
}

extension SpoofSharing: WKScriptMessageHandlerWithReply {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        Task { @MainActor in
            do { replyHandler(try await self.receive(message), nil) }
            catch {
                if (message.body as? [String: String])?["action"] == "frame" { replyHandler(["ended": true], nil) }
                else { replyHandler(nil, error.localizedDescription) }
            }
        }
    }
}

/// A window entering or leaving full screen moves between Spaces; that is
/// not the pointer leaving the page.
@MainActor
enum FullScreenSettle {
    private static var until: [ObjectIdentifier: Date] = [:]
    private static var watching = false

    static func settling(_ window: NSWindow) -> Bool {
        watch()
        return (until[ObjectIdentifier(window)] ?? .distantPast) > Date()
    }

    private static func watch() {
        guard !watching else { return }
        watching = true
        let center = NotificationCenter.default
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                     NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let window = note.object as? NSWindow else { return }
                MainActor.assumeIsolated { until[ObjectIdentifier(window)] = Date().addingTimeInterval(0.8) }
            }
        }
    }
}

/// What the user chose to share, and what the website is told it is.
struct ShareChoice: Sendable, Equatable {
    /// nil shares the requesting tab; otherwise the entire display.
    var display: CGDirectDisplayID?
    /// The reported display surface: "monitor" or "browser".
    var surface: String
}

/// The share confirmation sheet: share this tab or an entire screen and, in
/// Spoof Mode, report it to the website as a full screen or a single tab
/// (Prism's "Report to website as").
@MainActor enum ShareConsent {
    static let reportAsKey = "spoof.shareReportAs"

    /// Test runs answer the sheet without showing it (the bench's `spoof`).
    static var automaticAnswer: ShareChoice?

    static func ask(host: String, window: NSWindow, reportAs: Bool, offersScreens: Bool) async -> ShareChoice? {
        if Store.testing, let automaticAnswer { return automaticAnswer }
        let displays = offersScreens ? DisplayCapture.displays : []
        let alert = NSAlert()
        alert.messageText = "Share with \(host)?"
        alert.informativeText = displays.isEmpty
            ? "Only this tab's website will be shared, without browser controls. Switching tabs won't change the shared page. Stop from the Sharing menu in the macOS menu bar."
            : "This tab shares only its website, without browser controls. Entire screen shares everything on that display, including the pointer, and needs Screen Recording permission. Stop from the Sharing menu in the macOS menu bar."
        alert.addButton(withTitle: "Don't Allow")
        alert.addButton(withTitle: "Share")
        let form = ShareForm(displays: displays, reportAs: reportAs,
                             rememberedSurface: Store.settings.string(forKey: reportAsKey))
        alert.accessoryView = form.view
        let response = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        guard response == .alertSecondButtonReturn else { return nil }
        let choice = form.choice
        if reportAs { Store.settings.set(choice.surface, forKey: reportAsKey) }
        return choice
    }
}

/// The sheet's controls. Report-as follows the shared target until the user
/// picks it explicitly, as in Prism.
@MainActor private final class ShareForm: NSObject {
    let view: NSView
    private let target: NSPopUpButton?
    private let report: NSPopUpButton?
    private let displays: [DisplayCapture.Display]
    private let rememberedSurface: String?
    private var reportChosen = false

    init(displays: [DisplayCapture.Display], reportAs: Bool, rememberedSurface: String?) {
        self.displays = displays
        self.rememberedSurface = rememberedSurface
        var rows: [(String, NSPopUpButton)] = []
        if displays.isEmpty { target = nil } else {
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.addItem(withTitle: "This tab")
            for display in displays {
                popup.addItem(withTitle: displays.count == 1 ? "Entire screen" : "Entire screen — \(display.name)")
            }
            rows.append(("Share:", popup))
            target = popup
        }
        if reportAs {
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.addItems(withTitles: ["Full screen", "Single tab"])
            popup.selectItem(at: rememberedSurface == "browser" ? 1 : 0)
            rows.append(("Report to website as:", popup))
            report = popup
        } else { report = nil }
        let width: CGFloat = 320, rowHeight: CGFloat = 30
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: CGFloat(rows.count) * rowHeight))
        for (index, (title, popup)) in rows.enumerated() {
            let y = CGFloat(rows.count - 1 - index) * rowHeight
            let label = NSTextField(labelWithString: title)
            label.alignment = .right
            label.frame = NSRect(x: 0, y: y + 6, width: 146, height: 18)
            popup.frame = NSRect(x: 150, y: y + 1, width: width - 150, height: 26)
            container.addSubview(label); container.addSubview(popup)
        }
        view = container
        super.init()
        target?.target = self; target?.action = #selector(targetChanged)
        report?.target = self; report?.action = #selector(reportChanged)
    }

    @objc private func targetChanged() {
        guard let report, !reportChosen else { return }
        let sharesScreen = (target?.indexOfSelectedItem ?? 0) > 0
        report.selectItem(at: sharesScreen ? 0 : (rememberedSurface == "browser" ? 1 : 0))
    }

    @objc private func reportChanged() { reportChosen = true }

    var choice: ShareChoice {
        let index = target?.indexOfSelectedItem ?? 0
        let display = index > 0 && index <= displays.count ? displays[index - 1].id : nil
        let surface: String
        if let report { surface = report.indexOfSelectedItem == 1 ? "browser" : "monitor" }
        else { surface = display == nil ? "browser" : "monitor" }
        return ShareChoice(display: display, surface: surface)
    }
}
