import AppKit
import WebKit

/// Keep the web view in Search's own window while AppKit moves that window
/// to its full-screen Space. WebKit still owns the page's Fullscreen API
/// and the media controls.
@MainActor
enum InWindowFullScreen {
    nonisolated static let key = "fullscreen.inWindow"

    private typealias SetClient = @convention(c) (UnsafeRawPointer, UnsafeRawPointer?) -> Void
    private typealias Complete = @convention(c) (OpaquePointer, OpaquePointer?) -> Void
    private typealias RequestExit = @convention(c) (UnsafeRawPointer) -> Void

    private struct Client {
        var version: CInt = 0
        var info: UnsafeRawPointer?
        var willEnter: @convention(c) (OpaquePointer, OpaquePointer, UnsafeRawPointer?) -> Void
        var beganEnter: @convention(c) (OpaquePointer, CGRect, CGRect, UnsafeRawPointer?) -> Void
        var exit: (@convention(c) (OpaquePointer, UnsafeRawPointer?) -> Void)?
        var beganExit: (@convention(c) (OpaquePointer, CGRect, CGRect, OpaquePointer, UnsafeRawPointer?) -> Void)?
    }

    private final class ClientBox {
        var client: Client
        init(client: Client) {
            self.client = client
        }
    }

    private static func page(from info: UnsafeRawPointer?) -> PageView? {
        guard let info else {
            return nil
        }
        return Unmanaged<PageView>.fromOpaque(info).takeUnretainedValue()
    }

    private static let api: (set: SetClient, complete: Complete, exit: RequestExit)? = {
        guard let webkit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW),
              let set = dlsym(webkit, "WKPageSetFullScreenClientForTesting"),
              let complete = dlsym(webkit, "WKCompletionListenerComplete"),
              let exit = dlsym(webkit, "WKPageRequestExitFullScreen"),
              WKWebView.instancesRespond(to: NSSelectorFromString("_pageRefForTransitionToWKWebView"))
        else {
            return nil
        }
        return (
            unsafeBitCast(set, to: SetClient.self),
            unsafeBitCast(complete, to: Complete.self),
            unsafeBitCast(exit, to: RequestExit.self)
        )
    }()

    static var available: Bool {
        api != nil
    }

    private static var clients = NSMapTable<WKWebView, ClientBox>.weakToStrongObjects()

    private final class Session {
        enum Phase { case entering, entered, alreadyFullScreen, exiting }
        weak var page: PageView?
        var phase: Phase

        init(page: PageView, phase: Phase) {
            self.page = page
            self.phase = phase
        }
    }

    private static let sessions = NSMapTable<NSWindow, Session>.weakToStrongObjects()
    private static let watchdogLimit: TimeInterval = 30

    private static let windowWatches: [NSObjectProtocol] = {
        let center = NotificationCenter.default
        return [
            center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard let window = note.object as? NSWindow,
                          let session = sessions.object(forKey: window),
                          session.phase == .entering else {
                        return
                    }
                    windowEntered(window, session: session)
                }
            },
            center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard let window = note.object as? NSWindow else {
                        return
                    }
                    sessions.object(forKey: window)?.phase = .exiting
                }
            },
            center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    if let window = note.object as? NSWindow {
                        windowExited(window)
                    }
                }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    if let window = note.object as? NSWindow {
                        sessions.removeObject(forKey: window)
                    }
                }
            },
        ]
    }()

    static func beginWindowFullScreen(_ page: PageView) {
        guard page.usesInWindowFullScreen else {
            return
        }
        guard page.fullscreenState == .enteringFullscreen || page.fullscreenState == .inFullscreen else {
            return
        }
        guard let window = page.window,
              let browser = Browsers.browser(for: window),
              window.isOnActiveSpace else {
            return
        }
        _ = windowWatches
        if let session = sessions.object(forKey: window) {
            guard session.phase != .exiting else {
                return
            }
            session.page = page
            return
        }
        let alreadyFullScreen = window.styleMask.contains(.fullScreen) || browser.fullScreen
        let session = Session(page: page, phase: alreadyFullScreen ? .alreadyFullScreen : .entering)
        sessions.setObject(session, forKey: window)
        guard !alreadyFullScreen else {
            return
        }
        window.toggleFullScreen(nil)
        armWatchdog(window, session: session, phase: .entering)
    }

    static func syncSession(_ page: PageView) {
        guard page.usesInWindowFullScreen else {
            return
        }
        guard page.fullscreenState == .enteringFullscreen || page.fullscreenState == .inFullscreen else {
            return
        }
        guard let window = page.window else {
            return
        }
        if let session = sessions.object(forKey: window) {
            guard session.phase != .exiting else {
                return
            }
            session.page = page
            return
        }
        beginWindowFullScreen(page)
    }

    static func ended(_ page: PageView) {
        guard page.usesInWindowFullScreen else {
            return
        }
        let keys = sessions.keyEnumerator()
        while let window = keys.nextObject() as? NSWindow {
            guard let session = sessions.object(forKey: window), session.page === page else {
                continue
            }
            session.page = nil
            switch session.phase {
            case .alreadyFullScreen:
                sessions.removeObject(forKey: window)
            case .entered:
                leaveWindowFullScreen(window, session: session)
            case .entering:
                if window.styleMask.contains(.fullScreen) {
                    session.phase = .exiting
                    window.toggleFullScreen(nil)
                    armWatchdog(window, session: session, phase: .exiting)
                } else {
                    sessions.removeObject(forKey: window)
                }
            case .exiting:
                break
            }
            return
        }
    }

    private static func leaveWindowFullScreen(_ window: NSWindow, session: Session) {
        DispatchQueue.main.async { [weak window, weak session] in
            guard let window,
                  let session,
                  sessions.object(forKey: window) === session,
                  session.phase == .entered,
                  session.page == nil else {
                return
            }
            session.phase = .exiting
            window.toggleFullScreen(nil)
            armWatchdog(window, session: session, phase: .exiting)
        }
    }

    private static func windowEntered(_ window: NSWindow, session: Session) {
        session.phase = .entered
        if session.page == nil {
            leaveWindowFullScreen(window, session: session)
        }
    }

    private static func windowExited(_ window: NSWindow) {
        guard let session = sessions.object(forKey: window) else {
            return
        }
        sessions.removeObject(forKey: window)
        guard let page = session.page, page.fullscreenState == .inFullscreen else {
            return
        }
        leave(page)
    }

    private static func armWatchdog(_ window: NSWindow, session: Session, phase: Session.Phase) {
        DispatchQueue.main.asyncAfter(deadline: .now() + watchdogLimit) { [weak window, weak session] in
            guard let window,
                  let session,
                  sessions.object(forKey: window) === session,
                  session.phase == phase else {
                return
            }
            if phase == .entering {
                if window.styleMask.contains(.fullScreen) {
                    windowEntered(window, session: session)
                } else {
                    sessions.removeObject(forKey: window)
                }
            } else if phase == .exiting {
                sessions.removeObject(forKey: window)
            }
        }
    }

    static func update(_ web: PageView) {
        let enabled = Store.settings.bool(forKey: key)
        guard web.usesInWindowFullScreen != enabled,
              web.fullscreenState == .notInFullscreen,
              let api,
              let page = PageView.pageRef(of: web) else {
            return
        }
        if enabled {
            _ = windowWatches
            let token = Unmanaged.passUnretained(web).toOpaque()
            let box = ClientBox(client: Client(
                info: token,
                willEnter: { _, listener, info in
                    MainActor.assumeIsolated {
                        InWindowFullScreen.api?.complete(listener, nil)
                        if let page = InWindowFullScreen
                            .page(from: info) {
                            InWindowFullScreen.beginWindowFullScreen(page)
                        }
                    }
                },
                beganEnter: { _, _, _, info in
                    MainActor.assumeIsolated {
                        if let page = InWindowFullScreen
                            .page(from: info) {
                            InWindowFullScreen.syncSession(page)
                        }
                    }
                }
            ))
            clients.setObject(box, forKey: web)
            api.set(page, &box.client)
        } else {
            clients.removeObject(forKey: web)
            api.set(page, nil)
        }
        web.usesInWindowFullScreen = enabled
    }

    static func updatePages() {
        for web in Web.pages.allObjects {
            update(web)
        }
    }

    static func leave(_ web: PageView) {
        guard web.usesInWindowFullScreen else {
            return
        }
        if web.fullscreenState == .enteringFullscreen {
            web.leavesInWindowFullScreenOnEntry = true
            return
        }
        guard web.fullscreenState == .inFullscreen,
              let page = PageView.pageRef(of: web) else {
            return
        }
        api?.exit(page)
    }
}
