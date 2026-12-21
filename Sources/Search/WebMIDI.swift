import AppKit
import CoreMIDI
import WebKit

/// A grant belongs to one top-level document. Even when tabs share a content
/// controller, devices and pending replies never cross between web views.
@MainActor final class WebMIDI: NSObject, WKScriptMessageHandlerWithReply {
    typealias Reply = @MainActor @Sendable (Any?, String?) -> Void
    private static let sessions = NSMapTable<WKWebView, MIDIInputSession>.weakToStrongObjects()
    /// A page told no isn't asked again until it goes (reload, leave,
    /// close): otherwise it could put the sheet back up as soon as it's
    /// answered, over and over.
    private static let refused = NSMapTable<WKWebView, NSString>.weakToStrongObjects()

    // Keep window.webkit out of the page world, as the passkey relay does.
    static let bridge = #"""
    (() => {
      const handler = window.webkit?.messageHandlers?.searchMIDI;
      if (!handler || !isSecureContext || top !== window) return;
      // Read here, in Search's world, where the page can't stand in for it.
      const activation = navigator.userActivation;
      window.addEventListener('search-midi-request', async event => {
        let message;
        try { message = JSON.parse(event.detail); } catch { return; }
        if (!message || typeof message.id !== 'string' || typeof message.token !== 'string') return;
        const { id, action, token } = message;
        const response = { id };
        // Asking needs a click or a key press on the page, as Safari's and
        // Chrome's permission prompts do: a page can't raise the sheet by itself.
        if (action === 'request' && !activation?.isActive) {
          response.error = 'NotAllowedError';
          window.dispatchEvent(new CustomEvent('search-midi-response', { detail: JSON.stringify(response) }));
          return;
        }
        try { response.value = await handler.postMessage({ action, token }); }
        catch (error) { response.error = String(error); }
        window.dispatchEvent(new CustomEvent('search-midi-response', { detail: JSON.stringify(response) }));
      });
    })();
    """#

    /// Settings › Privacy › Let sites ask to read a MIDI keyboard.
    static let key = "sites.midi"

    /// Pages see Web MIDI only with the setting on, and never in a private tab.
    static func offered(shy: Bool) -> Bool { !shy && Shared.prefs.webMIDI }

    static func install(on controller: WKUserContentController) {
        controller.addScriptMessageHandler(WebMIDI(), contentWorld: Web.world, name: "searchMIDI")
    }

    static func uninstall(from controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: "searchMIDI", contentWorld: Web.world)
    }

    static func reset(_ web: WKWebView?) {
        guard let web else { return }
        refused.removeObject(forKey: web)
        end(web)
    }

    /// The setting went off: every grant ends now.
    static func endAll() {
        for web in sessions.keyEnumerator().allObjects.compactMap({ $0 as? WKWebView }) { end(web) }
    }

    /// The session ends; a refusal stays with the page.
    private static func end(_ web: WKWebView) {
        guard let session = sessions.object(forKey: web) else { return }
        sessions.removeObject(forKey: web)
        session.stop()
    }

    private static func origin(_ frame: WKFrameInfo, _ web: WKWebView) -> String? {
        let origin = frame.securityOrigin
        let scheme = origin.protocol.lowercased(), host = origin.host.lowercased()
        guard frame.isMainFrame, !host.isEmpty,
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)),
              let url = Passkeys.committed(web), url.scheme == scheme, url.host()?.lowercased() == host
        else { return nil }
        let standard = scheme == "https" ? 443 : 80
        let port = origin.port == 0 ? standard : origin.port
        guard (url.port ?? standard) == port else { return nil }
        return scheme + "://" + host + (port == standard ? "" : ":\(port)")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping Reply) {
        guard let web = message.webView, Self.offered(shy: !web.configuration.websiteDataStore.isPersistent),
              let origin = Self.origin(message.frameInfo, web),
              let body = message.body as? [String: String], let action = body["action"],
              let token = body["token"], UUID(uuidString: token) != nil
        else { return reply(nil, "NotAllowedError") }

        if let session = Self.sessions.object(forKey: web) {
            guard session.token == token, session.origin == origin else { return reply(nil, "NotAllowedError") }
            switch action {
            case "next": session.next(reply)
            case "close": Self.end(web); reply(true, nil)
            default: reply(nil, "InvalidStateError")
            }
            return
        }

        guard action == "request", (Self.refused.object(forKey: web) as String?) != origin,
              let window = web.window, window.isKeyWindow,
              window.attachedSheet == nil, !web.isHiddenOrHasHiddenAncestor, !web.visibleRect.isEmpty
        else { return reply(nil, "NotAllowedError") }
        let session = MIDIInputSession(token: token, origin: origin)
        Self.sessions.setObject(session, forKey: web)
        let alert = NSAlert()
        alert.messageText = "Allow \(origin) to read MIDI input?"
        alert.informativeText = "This page can read notes and controls from all MIDI devices, including devices you connect later, even in the background. Access ends when you reload, leave or close this page."
        alert.addButton(withTitle: "Don’t Allow")
        alert.addButton(withTitle: "Allow")
        session.sheet = alert.window
        let frame = message.frameInfo
        alert.beginSheetModal(for: window) { [weak web, weak session] response in
            guard let web, let session, Self.sessions.object(forKey: web) === session else {
                return reply(nil, "AbortError")
            }
            session.sheet = nil
            guard response == .alertSecondButtonReturn, Self.origin(frame, web) == origin,
                  web.window === window, !web.isHiddenOrHasHiddenAncestor, !web.visibleRect.isEmpty else {
                Self.end(web)
                if response == .alertFirstButtonReturn { Self.refused.setObject(origin as NSString, forKey: web) }
                return reply(nil, "NotAllowedError")
            }
            guard session.start() else {
                Self.end(web)
                return reply(nil, "AbortError")
            }
            reply(["inputs": session.inputs], nil)
        }
    }
}

@MainActor private final class MIDIInputSession {
    let token: String
    let origin: String
    weak var sheet: NSWindow?
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var devices: [MIDIEndpointRef: [String: String]] = [:]
    private var events: [[String: Any]] = []
    private var waiting: WebMIDI.Reply?
    var inputs: [[String: String]] { devices.values.sorted { $0["id"]! < $1["id"]! } }

    init(token: String, origin: String) {
        self.token = token
        self.origin = origin
    }

    func stop() {
        if let sheet { sheet.sheetParent?.endSheet(sheet) }
        if client != 0 { MIDIClientDispose(client) }
        client = 0
        port = 0
        devices.removeAll()
        waiting?(nil, "AbortError")
        waiting = nil
    }

    deinit {
        if client != 0 { MIDIClientDispose(client) }
    }

    // Reply only through the requesting JS context. Evaluating a callback
    // on the web view could hand a queued key press to a new document.
    func next(_ reply: @escaping WebMIDI.Reply) {
        guard port != 0, waiting == nil else { return reply(nil, "InvalidStateError") }
        waiting = reply
        flush()
    }

    private func flush() {
        guard !events.isEmpty, let reply = waiting else { return }
        waiting = nil
        let batch = events
        events = []
        reply(batch, nil)
    }

    func start() -> Bool {
        let name = "Search MIDI Input" as CFString
        guard MIDIClientCreateWithBlock(name, &client, { [weak self] notification in
            switch notification.pointee.messageID {
            case .msgSetupChanged, .msgObjectAdded, .msgObjectRemoved, .msgPropertyChanged:
                DispatchQueue.main.async { self?.refresh() }
            default: break
            }
        }) == noErr else { return false }
        guard MIDIInputPortCreateWithProtocol(client, name, ._1_0, &port, { [weak self] list, context in
            let endpoint = MIDIEndpointRef(UInt(bitPattern: context))
            let messages = MIDIInputSession.decode(list)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, let id = self.devices[endpoint]?["id"] else { return }
                for message in messages where self.events.count < 1024 {
                    self.events.append(["id": id, "data": message])
                }
                self.flush()
            }
        }) == noErr else { return false }
        refresh()
        events.removeAll()
        return true
    }

    private func refresh() {
        guard port != 0 else { return }
        var current: [MIDIEndpointRef: [String: String]] = [:]
        for index in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(index)
            guard source != 0 else { continue }
            var offline: Int32 = 0
            MIDIObjectGetIntegerProperty(source, kMIDIPropertyOffline, &offline)
            guard offline == 0 else { continue }
            if devices[source] == nil {
                let context = UnsafeMutableRawPointer(bitPattern: UInt(source))
                guard MIDIPortConnectSource(port, source, context) == noErr else { continue }
            }
            func property(_ key: CFString) -> String? {
                var value: Unmanaged<CFString>?
                guard MIDIObjectGetStringProperty(source, key, &value) == noErr else { return nil }
                return value?.takeRetainedValue() as String?
            }
            var id = Int32(bitPattern: source)
            MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &id)
            current[source] = ["id": String(id), "name": property(kMIDIPropertyDisplayName) ?? "MIDI Input",
                               "manufacturer": property(kMIDIPropertyManufacturer) ?? "", "version": ""]
        }
        guard current != devices else { return }
        for source in devices.keys where current[source] == nil { MIDIPortDisconnectSource(port, source) }
        devices = current
        if events.count >= 1024 { events.removeAll() }
        events.append(["inputs": inputs])
        flush()
    }

    // CoreMIDI converts to MIDI 1.0 Universal MIDI Packets. Skip entire
    // multiword messages, especially SysEx, so payloads never become notes.
    nonisolated static func decode(_ list: UnsafePointer<MIDIEventList>) -> [[UInt8]] {
        let lengths = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]
        var result: [[UInt8]] = []
        for packet in list.unsafeSequence() {
            let words = packet.words()
            var i = words.startIndex
            while i < words.endIndex {
                let word = words[i], type = Int(word >> 28)
                i += lengths[type]
                let status = UInt8(truncatingIfNeeded: word >> 16)
                let first = UInt8(truncatingIfNeeded: word >> 8), second = UInt8(truncatingIfNeeded: word)
                switch (type, status) {
                case (2, 0xC0...0xDF), (1, 0xF1), (1, 0xF3): result.append([status, first])
                case (2, 0x80...0xEF), (1, 0xF2): result.append([status, first, second])
                case (1, 0xF6), (1, 0xF8...0xFF): result.append([status])
                default: break
                }
            }
        }
        return result
    }
}
