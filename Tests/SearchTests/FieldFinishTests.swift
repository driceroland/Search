import AppKit
import XCTest
@testable import Search

/// Return on an address the grey ending finished goes to the row it was
/// finished from, at that row's own address: "youtube" finished as
/// youtube.com from a visit to www.youtube.com goes to the www, as a click
/// on the row does. And Shift-Return in the field over other apps searches
/// with the engine chosen for it, as in the window's own field.
@MainActor
final class FieldFinishTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let page = URL(string: "https://www.tubefinish.example/")!

    func testFinishedFromAWwwVisitGoesToTheWww() throws {
        try withBrowser { browser, _ in
            browser.typed = "tubefin"
            XCTAssertEqual(browser.completed, "tubefinish.example", "finished without the www, as always")
            XCTAssertEqual(History.finishedPlace(browser.completed, among: browser.offers), page)
            browser.submit()
            XCTAssertEqual(browser.active?.address, page, "Return went where the row goes, not to the bare name")
        }
    }

    func testAnAddressNoRowReadsAsIsTakenAsTyped() throws {
        try withBrowser { browser, _ in
            browser.typed = "tubefin"
            XCTAssertNil(History.finishedPlace("tubefinish.example/other", among: browser.offers))
            XCTAssertNil(History.finishedPlace("", among: browser.offers))
        }
    }

    func testLauncherReturnOnAFinishedAddressGoesToTheWww() throws {
        try withBrowser { browser, launcher in
            launcher.show()
            launcher.type("tubefin")
            XCTAssertEqual(launcher.completed, "tubefinish.example")
            launcher.submit()
            XCTAssertEqual(browser.active?.address, page)
        }
    }

    func testTypedFullBareDomainGoesToTheWww() throws {
        try withBrowser { browser, _ in
            browser.typed = "tubefinish.example"
            XCTAssertNil(browser.ending)
            browser.submit()
            XCTAssertEqual(browser.active?.address, page, "typing the bare domain in full still goes to its www history address")
        }
        try withBrowser { browser, launcher in
            launcher.show()
            launcher.type("tubefinish.example")
            XCTAssertNil(launcher.ending)
            launcher.submit()
            XCTAssertEqual(browser.active?.address, page)
        }
    }

    func testBareYouTubeCanonicalizesToWww() {
        XCTAssertEqual(Address.canonical(URL(string: "https://youtube.com")!)?.absoluteString, "https://www.youtube.com")
        XCTAssertEqual(Address.canonical(URL(string: "https://youtube.com/")!)?.absoluteString, "https://www.youtube.com/")
        XCTAssertEqual(Address.canonical(URL(string: "http://youtube.com/watch?v=abc#t=5")!)?.absoluteString, "https://www.youtube.com/watch?v=abc#t=5")
        XCTAssertEqual(Address.canonical(URL(string: "https://YOUTUBE.COM/feed/subscriptions")!)?.absoluteString, "https://www.youtube.com/feed/subscriptions")
        XCTAssertNil(Address.canonical(URL(string: "https://www.youtube.com/")!))
        XCTAssertNil(Address.canonical(URL(string: "https://music.youtube.com/")!))
        XCTAssertNil(Address.canonical(URL(string: "https://m.youtube.com/")!))
        XCTAssertNil(Address.canonical(URL(string: "https://studio.youtube.com/")!))
        XCTAssertNil(Address.canonical(URL(string: "https://accounts.youtube.com/")!))
        XCTAssertNil(Address.canonical(URL(string: "https://youtube.com:8443/")!))
        XCTAssertNil(Address.canonical(URL(string: "https://example.com/")!))
    }

    func testLauncherShiftReturnSearchesWithTheShiftEngine() throws {
        try withBrowser { browser, launcher in
            let prefs = browser.prefs
            let saved = (prefs.engine, prefs.shiftEngine)
            defer { (prefs.engine, prefs.shiftEngine) = saved }
            prefs.engine = .ecosia
            prefs.shiftEngine = .google
            launcher.show()
            launcher.type("skunk works")
            let shiftReturn = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0, windowNumber: 0,
                context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            XCTAssertTrue(launcher.take(shiftReturn), "the key is the launcher's")
            let address = try XCTUnwrap(browser.active?.address)
            XCTAssertEqual(address.host(), "www.google.com")
            XCTAssertEqual(URLComponents(url: address, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "q" }?.value, "skunk works")
        }
    }

    func testLauncherShiftReturnWithNoEngineIsLeftToReturn() throws {
        try withBrowser { browser, launcher in
            let prefs = browser.prefs
            let saved = prefs.shiftEngine
            defer { prefs.shiftEngine = saved }
            prefs.shiftEngine = nil
            launcher.show()
            launcher.type("skunk works")
            let shiftReturn = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0, windowNumber: 0,
                context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            XCTAssertFalse(launcher.take(shiftReturn), "plain Return handles it")
        }
    }

    private func withBrowser(_ body: (Browser, Launcher) throws -> Void) rethrows {
        _ = NSApplication.shared
        let activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        let previous = Front.shared.browser
        let prefs = browser.prefs
        let saved = (prefs.launcher, prefs.launcherLittle, prefs.bench, prefs.returnTakesTop)
        let launcher = Launcher()
        browser.history.record(page, title: "Tube Finish")
        Front.shared.set(browser)
        defer {
            launcher.dismiss(keeping: false)
            (prefs.launcher, prefs.launcherLittle, prefs.bench, prefs.returnTakesTop) = saved
            Front.shared.set(previous)
            browser.history.forget(History.identity(for: page))
            browser.closeAll()
            window.close()
            NSApp.setActivationPolicy(activationPolicy)
        }
        prefs.launcher = true
        prefs.launcherLittle = false
        prefs.bench = true
        prefs.returnTakesTop = false
        browser.newTab()
        browser.edit()
        try body(browser, launcher)
    }
}
