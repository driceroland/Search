import AppKit
import ObjectiveC
import SwiftUI
import XCTest
@testable import Search

/// The layers over each page (PaneLayers) follow the frames the stage lays
/// its pages out at, never on a spring: sprung down to nothing as a tab
/// closed or the field came up over it, they overshot below zero, and AppKit
/// was handed a view of negative width and height on each frame of it, over
/// a hundred times in a row before the Update Constraints loop that quit
/// Search on macOS 15 (#2139). In a window that is never seen (Tests/NoWindows).
@MainActor
final class PaneLayersGeometryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    nonisolated(unsafe) static var negative: [String] = []

    private func spin(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testNoViewIsSizedBelowZeroAsTabsComeAndGo() throws {
        _ = NSApplication.shared
        let real = try XCTUnwrap(class_getInstanceMethod(NSView.self, #selector(NSView.setFrameSize(_:))))
        let watch = try XCTUnwrap(class_getInstanceMethod(
            NSView.self,
            #selector(NSView.paneLayersTestSetFrameSize(_:))
        ))
        method_exchangeImplementations(real, watch)
        defer { method_exchangeImplementations(real, watch) }
        Self.negative = []

        let browser = Browser(record: WindowRecord())
        let slot = WindowSlot(browser)
        // As in SwiftUI's own window: the slot in a representable (SceneRoot).
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1710, height: 1069),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: Root(slot: slot))
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        spin(0.5)

        let first = browser.open(URL(string: "data:text/html,<input autofocus>")!, foreground: true)
        spin(0.5)
        let second = browser.open(URL(string: "data:text/html,<p>two")!, foreground: true)
        spin(0.5)
        browser.select(first)
        spin(0.3)
        browser.launch()
        spin(0.4)
        browser.dismiss()
        spin(0.4)
        browser.close(second)
        spin(0.4)
        browser.close(first)
        spin(0.6)

        XCTAssertEqual(Self.negative, [])
    }

    private struct Root: View {
        let slot: WindowSlot
        var body: some View {
            Host(slot: slot).ignoresSafeArea()
        }

        struct Host: NSViewRepresentable {
            let slot: WindowSlot
            func makeNSView(context: Context) -> NSView {
                let view = NSView(frame: NSRect(origin: .zero, size: slot.frame.size))
                slot.frame = view.bounds
                slot.autoresizingMask = [.width, .height]
                view.addSubview(slot)
                return view
            }
            func updateNSView(_ view: NSView, context: Context) {}
        }
    }
}

extension NSView {
    /// In place of setFrameSize while PaneLayersGeometryTests watches.
    @objc func paneLayersTestSetFrameSize(_ size: NSSize) {
        if size.width < 0 || size.height < 0 {
            PaneLayersGeometryTests.negative.append("\(type(of: self)) \(size)")
        }
        paneLayersTestSetFrameSize(size)
    }
}
