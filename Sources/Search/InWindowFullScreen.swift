import AppKit
import WebKit

/// Keep the web view in Search's own window while AppKit moves that window
/// to its full-screen Space. WebKit still owns the page's Fullscreen API
/// and the media controls.
@MainActor
enum InWindowFullScreen {
    nonisolated static let key = "fullscreen.inWindow"

    // WKPageFullScreenClientV0, from WebKit's C API. Look up the symbols
    // together so a system without this client keeps its usual fullscreen.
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

    private static let api: (set: SetClient, complete: Complete, exit: RequestExit)? = {
        guard let webkit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW),
              let set = dlsym(webkit, "WKPageSetFullScreenClientForTesting"),
              let complete = dlsym(webkit, "WKCompletionListenerComplete"),
              let exit = dlsym(webkit, "WKPageRequestExitFullScreen"),
              WKWebView.instancesRespond(to: NSSelectorFromString("_pageRefForTransitionToWKWebView")) else { return nil }
        return (unsafeBitCast(set, to: SetClient.self), unsafeBitCast(complete, to: Complete.self),
                unsafeBitCast(exit, to: RequestExit.self))
    }()

    static var available: Bool { api != nil }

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
    private static let windows = NotificationCenter.default
    private static let windowWatches = [
        windows.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, let session = sessions.object(forKey: window),
                      session.phase == .entering else { return }
                didEnter(window, session: session)
            }
        },
        windows.addObserver(forName: NSWindow.willExitFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow else { return }
                sessions.object(forKey: window)?.phase = .exiting
            }
        },
        windows.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                if let window = note.object as? NSWindow { finish(window) }
            }
        },
        windows.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                if let window = note.object as? NSWindow { sessions.removeObject(forKey: window) }
            }
        },
    ]

    static func entered(_ page: PageView) {
        guard page.usesInWindowFullScreen, page.fullscreenState == .inFullscreen,
              let window = page.window, let browser = Browsers.browser(for: window),
              window.isOnActiveSpace else {
            leave(page)
            return
        }
        _ = windowWatches
        if let session = sessions.object(forKey: window) {
            if session.phase == .exiting { leave(page) }
            else { session.page = page }
            return
        }
        let alreadyFullScreen = window.styleMask.contains(.fullScreen) || browser.fullScreen
        let session = Session(page: page, phase: alreadyFullScreen ? .alreadyFullScreen : .entering)
        sessions.setObject(session, forKey: window)
        if !alreadyFullScreen { toggle(window, session: session) }
    }

    static func ended(_ page: PageView) {
        guard page.usesInWindowFullScreen else { return }
        let windows = sessions.keyEnumerator()
        while let window = windows.nextObject() as? NSWindow {
            guard let session = sessions.object(forKey: window), session.page === page else { continue }
            session.page = nil
            if session.phase == .alreadyFullScreen {
                sessions.removeObject(forKey: window)
            } else if session.phase == .entered {
                restore(window, session: session)
            }
            return
        }
    }

    private static func restore(_ window: NSWindow, session: Session) {
        DispatchQueue.main.async { [weak window, weak session] in
            guard let window, let session, sessions.object(forKey: window) === session,
                  session.phase == .entered, session.page == nil else { return }
            session.phase = .exiting
            toggle(window, session: session)
        }
    }

    private static func didEnter(_ window: NSWindow, session: Session) {
        session.phase = .entered
        if session.page == nil { restore(window, session: session) }
    }

    private static func toggle(_ window: NSWindow, session: Session) {
        let phase = session.phase
        window.toggleFullScreen(nil)
        // As with the window swaps in OneWindow, AppKit can give up without
        // a didEnter or didExit notice. Release our claim on that window then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak window, weak session] in
            guard let window, let session, sessions.object(forKey: window) === session,
                  session.phase == phase else { return }
            if phase == .entering, window.styleMask.contains(.fullScreen) {
                didEnter(window, session: session)
            } else {
                finish(window)
            }
        }
    }

    private static func finish(_ window: NSWindow) {
        let page = sessions.object(forKey: window)?.page
        sessions.removeObject(forKey: window)
        if let page { DispatchQueue.main.async { [weak page] in if let page { leave(page) } } }
    }

    static func update(_ web: PageView) {
        let enabled = Store.settings.bool(forKey: key)
        // Replacing a client during a transition makes WebKit close it.
        // The fullscreen state observer applies a pending change on exit.
        guard web.usesInWindowFullScreen != enabled, web.fullscreenState == .notInFullscreen,
              let api, let page = PageView.pageRef(of: web) else { return }
        if enabled {
            var client = Client(willEnter: { _, listener, _ in
                MainActor.assumeIsolated { InWindowFullScreen.api?.complete(listener, nil) }
            }, beganEnter: { _, _, _, _ in })
            api.set(page, &client)
        } else {
            api.set(page, nil)
        }
        web.usesInWindowFullScreen = enabled
    }

    static func updatePages() {
        for web in Web.pages.allObjects { update(web) }
    }

    static func leave(_ web: PageView) {
        guard web.usesInWindowFullScreen else { return }
        if web.fullscreenState == .enteringFullscreen {
            web.leavesInWindowFullScreenOnEntry = true
            return
        }
        guard web.fullscreenState == .inFullscreen,
              let page = PageView.pageRef(of: web) else { return }
        // WebKit can send this to the frame that owns fullscreen, including
        // a cross-origin video embedded in the page.
        api?.exit(page)
    }
}
