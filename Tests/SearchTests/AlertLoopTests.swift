import AppKit
import WebKit
import XCTest
@testable import Search

/// A page asking again the moment it's answered, `while (true) alert()`:
/// the window stayed under its sheet, OK after OK, only closing the tab
/// getting you out. Past the third in a row it's answered as dismissed at
/// once; a second later it may ask again.
@MainActor
final class AlertLoopTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAPageAskingInALoopIsAnsweredAfterTheThird() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let server = try LocalPageServer([
            "/": .init(type: "text/html; charset=utf-8", body: """
                <!doctype html><title>Asking</title><script>
                var n = 0;
                for (var i = 0; i < 6; i++) { alert('Alert ' + i); n++; }
                document.title = 'returned ' + n;
                setTimeout(function () { alert('A second later'); document.title = 'asked again'; }, 1500);
                </script>
                """),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let before = Dialogs.askedInTest.count
        let tab = browser.open(server.url("/"), foreground: true)

        try await until { tab.web.title == "returned 6" }
        XCTAssertEqual(Dialogs.askedInTest.count - before, 3, "three asked, the rest answered at once")

        try await until { tab.web.title == "asked again" }
        XCTAssertEqual(Dialogs.askedInTest.count - before, 4, "asked again once a second has gone by")
    }

    private func until(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(15)
        while !condition(), Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(condition())
    }
}
