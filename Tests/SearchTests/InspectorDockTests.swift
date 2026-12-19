import AppKit
import XCTest
@testable import Search

/// WebKit's own inspector classes are named WKInspector…; a stand-in here.
final class WKInspectorDockStandInView: NSView {}

/// A Web Inspector docked to the side of a page in Search's stage: WebKit
/// clips it to the window's contentLayoutRect, below the hidden title bar,
/// which left a strip of the window's background above its tabs. The stage
/// fills the height it was clipped to, and follows WebKit laying it out again.
@MainActor
final class InspectorDockTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func stage() -> (StageView, NSWindow) {
        _ = NSApplication.shared
        let stage = StageView(frame: CGRect(x: 0, y: 0, width: 1000, height: 700))
        let window = NSWindow(
            contentRect: CGRect(x: -20_000, y: -20_000, width: 1000, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = stage
        return (stage, window)
    }

    func testSideDockedInspectorFillsTheStageHeight() {
        let (stage, window) = stage()
        defer { window.close() }
        XCTAssertEqual(stage.safeAreaInsets.top, 0, "the stage runs under the hidden title bar")
        XCTAssertEqual(stage.safeAreaInsets.bottom, 0)
        XCTAssertEqual(stage.safeAreaInsets.left, 0)
        XCTAssertEqual(stage.safeAreaInsets.right, 0)

        // Docked to the right, clipped at the top to the window's contentLayoutRect.
        let side = WKInspectorDockStandInView(frame: CGRect(x: 420, y: 0, width: 580, height: 668))
        stage.addSubview(side)
        XCTAssertEqual(
            side.frame,
            CGRect(x: 420, y: 0, width: 580, height: 700),
            "the gap above the inspector's tab bar is gone"
        )

        // WebKit lays it out again on a change of contentLayoutRect or frame,
        // after the stage has had its own layout pass.
        side.frame = CGRect(x: 420, y: 0, width: 580, height: 660)
        XCTAssertEqual(
            side.frame,
            CGRect(x: 420, y: 0, width: 580, height: 700),
            "laid out again by WebKit, it still fills the stage"
        )
    }

    func testABottomDockKeepsItsOwnHeight() {
        let (stage, window) = stage()
        defer { window.close() }
        let bottom = WKInspectorDockStandInView(frame: CGRect(x: 0, y: 0, width: 1000, height: 300))
        stage.addSubview(bottom)
        XCTAssertEqual(
            bottom.frame,
            CGRect(x: 0, y: 0, width: 1000, height: 300),
            "docked underneath, the inspector's height is its share of the stage"
        )
    }

    func testResizedStageFitsASideDockedInspectorAgain() {
        let (stage, window) = stage()
        defer { window.close() }
        let side = WKInspectorDockStandInView(frame: CGRect(x: 420, y: 0, width: 580, height: 700))
        stage.addSubview(side)
        stage.setFrameSize(CGSize(width: 1100, height: 800))
        XCTAssertEqual(side.frame.size.height, 800, "the inspector still reaches the stage's top")
    }
}
