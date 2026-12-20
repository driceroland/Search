import Foundation
import WebKit

// A WebSocket for an extension's worker.
//
// WebKit runs an extension's service worker on the main thread of its web
// process, and a worker's WebSocket waits there, synchronously, for the main
// thread to set up its channel: the worker waits on itself, for ever, and
// every page of the extension freezes with it. 1Password opens one the moment
// a sign-in succeeds — the account was never added, the popup stopped
// answering, and nothing was offered on any page again.
//
// So in a worker the shim's WebSocket is made here instead, with URLSession,
// and its frames carried over a native port: text as it is, binary as
// base64. The Origin and the user agent are the ones Chrome would send.

@available(macOS 15.4, *)
@MainActor
enum ExtensionSocket {
    /// The native application the shim connects to for a socket.
    static let name = ExtensionShims.application + ".socket"

    /// One session for every socket of a profile; each task has its
    /// connection as its own delegate. Made again when the proxy changes: a
    /// session holds the configuration it was born with.
    private static func session(for profile: UUID) -> URLSession {
        ProxyNetwork.kept("extension-socket", for: profile) {
            let configuration = Self.configuration
            ProxyNetwork.stamp(configuration, for: profile)
            return URLSession(configuration: configuration, delegate: nil, delegateQueue: .main)
        }
    }

    /// Nothing kept between sockets: no cookies, no cache, no saved
    /// sign-ins. One session serves every extension of a profile.
    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return configuration
    }

    /// Held from the port's opening until either end lets go.
    private static var open: [ObjectIdentifier: Connection] = [:]

    static func connect(_ port: WKWebExtension.MessagePort, from extensionID: String, profile: UUID) {
        let connection = Connection(port: port, origin: "\(Extensions.scheme)://\(extensionID)", profile: profile)
        let key = ObjectIdentifier(connection)
        open[key] = connection
        connection.onEnd = { open[key] = nil }
    }

    @MainActor
    final class Connection: NSObject, URLSessionWebSocketDelegate {
        private let port: WKWebExtension.MessagePort
        private let origin: String
        private var task: URLSessionWebSocketTask?
        private var ended = false
        var onEnd: (() -> Void)?

        private let profile: UUID

        init(port: WKWebExtension.MessagePort, origin: String, profile: UUID) {
            self.port = port
            self.origin = origin
            self.profile = profile
            super.init()
            port.messageHandler = { [weak self] message, _ in
                MainActor.assumeIsolated { self?.take(message) }
            }
            port.disconnectHandler = { [weak self] _ in
                MainActor.assumeIsolated { self?.end(tellingPort: false) }
            }
            // WebKit loses a port a worker opens in its first moments; the
            // shim takes this for the sign that this one arrived.
            post(["ready": true])
        }

        private func take(_ message: Any?) {
            guard let message = message as? [String: Any] else {
                return
            }
            // The worker's shim asks every port to an app whether it has
            // arrived before sending on it (see ExtensionNative): this one
            // answers too, so the socket is never held waiting.
            if let word = message["__searchNative"] {
                if (word as? String) == "here?" {
                    post(["__searchNative": "here"])
                }
                return
            }
            if let address = message["open"] as? String {
                // Said again now that the worker is surely listening: the
                // first one, sent as the port opened, is often lost. The
                // worker says "open" until it hears back, so a repeat is
                // only answered.
                post(["ready": true])
                guard task == nil, !ended else {
                    return
                }
                start(
                    address,
                    protocols: message["protocols"] as? [String] ?? [],
                    userAgent: message["userAgent"] as? String
                )
            } else if let text = message["send"] as? String {
                task?.send(.string(text)) { _ in }
            } else if let encoded = message["sendBinary"] as? String, let data = Data(base64Encoded: encoded) {
                task?.send(.data(data)) { _ in }
            } else if message["close"] != nil {
                let code = (message["close"] as? Int)
                    .flatMap(URLSessionWebSocketTask.CloseCode.init(rawValue:)) ?? .normalClosure
                let reason = (message["reason"] as? String).map { Data($0.utf8) }
                // Closed before the opening arrived: a WebSocket closed while
                // connecting fails, and this one is never started.
                guard let task else {
                    return fail()
                }
                task.cancel(with: code, reason: reason)
            }
        }

        private func start(_ address: String, protocols: [String], userAgent: String?) {
            guard task == nil, let url = URL(string: address), ["ws", "wss"].contains(url.scheme?.lowercased()) else {
                fail()
                return
            }
            var request = URLRequest(url: url)
            request.setValue(origin, forHTTPHeaderField: "Origin")
            if let userAgent {
                request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            }
            if !protocols.isEmpty {
                request.setValue(protocols.joined(separator: ", "), forHTTPHeaderField: "Sec-WebSocket-Protocol")
            }
            let task = ExtensionSocket.session(for: profile).webSocketTask(with: request)
            task.delegate = self
            self.task = task
            task.resume()
        }

        /// Frames as they come, until the socket ends; how it ended is the
        /// delegate's to say.
        private func receive(from task: URLSessionWebSocketTask) {
            Task { [weak self] in
                while let message = try? await task.receive() {
                    guard let self, !self.ended else {
                        return
                    }
                    switch message {
                    case .string(let text):
                        self.post(["text": text])
                    case .data(let data):
                        self.post(["binary": data.base64EncodedString()])
                    @unknown default:
                        break
                    }
                }
            }
        }

        private func post(_ message: [String: Any]) {
            guard !port.isDisconnected else {
                return
            }
            port.sendMessage(message, completionHandler: nil)
        }

        private func fail() {
            post(["failed": true])
            post(["closed": 1006, "reason": "", "clean": false])
            end(tellingPort: true)
        }

        private func end(tellingPort: Bool) {
            guard !ended else {
                return
            }
            ended = true
            task?.cancel(with: .goingAway, reason: nil)
            if tellingPort, !port.isDisconnected {
                port.disconnect()
            }
            onEnd?()
        }

        nonisolated func urlSession(
            _ session: URLSession,
            webSocketTask: URLSessionWebSocketTask,
            didOpenWithProtocol chosen: String?
        ) {
            MainActor.assumeIsolated {
                post(["opened": chosen ?? ""])
                receive(from: webSocketTask)
            }
        }

        nonisolated func urlSession(
            _ session: URLSession,
            webSocketTask: URLSessionWebSocketTask,
            didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
            reason: Data?
        ) {
            MainActor.assumeIsolated {
                post([
                    "closed": closeCode.rawValue,
                    "reason": reason.map { String(decoding: $0, as: UTF8.self) } ?? "",
                    "clean": true,
                ])
                end(tellingPort: true)
            }
        }

        nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            MainActor.assumeIsolated {
                guard !ended else {
                    return
                }
                if error != nil {
                    fail()
                } else {
                    post(["closed": 1005, "reason": "", "clean": true])
                    end(tellingPort: true)
                }
            }
        }
    }
}
