import AppKit
import WebKit
import XCTest
@testable import Search

/// ⌘P's job (idea 1670): WebKit's own settings, untouched. The page's width
/// isn't forced to fit, nor its pages to the left, nor its printing view to
/// the window's size, and the app's shared print settings aren't changed by
/// printing. Nothing is shown and nothing is printed.
@MainActor
final class PrintJobTests: XCTestCase {
    func testJobKeepsTheSharedSettingsAndLeavesThemAlone() {
        let shared = NSPrintInfo.shared
        let pagination = shared.horizontalPagination
        let centered = shared.isHorizontallyCentered
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))

        let job = Browser.printing(web)

        XCTAssertFalse(job.printInfo === shared)
        XCTAssertEqual(shared.horizontalPagination, pagination)
        XCTAssertEqual(shared.isHorizontallyCentered, centered)
        XCTAssertNotEqual(job.printInfo.horizontalPagination, .fit)
        XCTAssertNotEqual(job.view?.frame, web.bounds)
    }
}
