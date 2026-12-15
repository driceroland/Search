import AppKit
import XCTest
@testable import Search

/// #2519: with the keyboard in the Web Inspector, ⌘F and the page's other
/// keys go to the inspector first, as they go to a page (ContentView.pageFirst).
/// WebKit's inspector classes are named WKInspector…; stand-ins here.
final class WKInspectorStandInView: NSView {}

@MainActor
final class InspectorKeysTests: XCTestCase {
    func testTheInspectorsOwnViewAndWhatIsInIt() {
        let inspector = WKInspectorStandInView()
        let inside = NSView()
        inspector.addSubview(inside)
        XCTAssertTrue(ContentView.inInspector(inspector))
        XCTAssertTrue(ContentView.inInspector(inside))
    }

    func testAnythingElseIsNot() {
        XCTAssertFalse(ContentView.inInspector(nil))
        XCTAssertFalse(ContentView.inInspector(NSView()))
        XCTAssertFalse(ContentView.inInspector(NSTextView()))
        XCTAssertFalse(ContentView.inInspector(NSWindow()))
    }
}
