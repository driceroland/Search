import AppKit
import Combine
import XCTest
@testable import Search

/// Pages out of sight are drawn together, twice a second at most (TabPace):
/// each change of one went through the whole window (#2878).
@MainActor
final class TabPaceTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTabsBehindAreToldTogetherAndHeardEachTime() {
        withBrowser { _, tabs in
            // By the icon: restore() says more than the title and address.
            var told = [0, 0], heard: [NSImage?] = []
            var watching = Set<AnyCancellable>()
            for n in 0..<2 { tabs[n].objectWillChange.sink { told[n] += 1 }.store(in: &watching) }
            tabs[0].$icon.dropFirst().sink { heard.append($0) }.store(in: &watching)

            let icons = (0..<30).map { _ in NSImage() }
            for icon in icons {
                tabs[0].icon = icon
                tabs[1].icon = icon
                XCTAssertTrue(tabs[0].icon === icon, "the value never waits")
                pause(0.02)
            }
            pause(TabPace.every + 0.2)
            XCTAssertEqual(heard, icons, "what listens hears each change")
            XCTAssertGreaterThan(told[0], 0)
            XCTAssertEqual(told[0], told[1], "one clock for every tab")
            XCTAssertLessThanOrEqual(told[0], 6, "sixty changes in about a second")
        }
    }

    func testTheLastChangeIsDrawn() {
        withBrowser { _, tabs in
            var seen = ""
            let watch = tabs[0].objectWillChange.sink { seen = tabs[0].title }
            defer { watch.cancel() }
            tabs[0].restore(url: address(1), title: "One")
            pause(0.1)
            tabs[0].restore(url: address(2), title: "Two")
            pause(TabPace.every + 0.2)
            XCTAssertEqual(seen, "Two")
        }
    }

    func testThePageInFrontAndOneOutsideTheRowAreToldAtOnce() {
        withBrowser { browser, tabs in
            let front = tabs[2]
            browser.select(front)
            let alone = Tab(bench: true)
            for tab in [front, alone] {
                var told = 0
                let watch = tab.objectWillChange.sink { told += 1 }
                tab.restore(url: address(7), title: "Now")
                XCTAssertGreaterThan(told, 0)
                watch.cancel()
            }
        }
    }

    // MARK: -

    private func address(_ n: Int) -> URL { URL(string: "https://example.invalid/\(n)")! }

    private func pause(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func withBrowser(_ body: (Browser, [Tab]) -> Void) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.closeAll()
        for n in 0..<3 {
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: address(100 + n), title: "tab \(n)")
        }
        browser.select(browser.tabs[2])
        pause(TabPace.every + 0.2)
        body(browser, browser.tabs)
    }
}
