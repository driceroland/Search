import AppKit
import SwiftUI
import XCTest
@testable import Search

/// SwiftUI's window gives the slot that holds the browser the room it
/// offers, as it is, rather than measuring everything inside by its fitting
/// size, and still no less than a browser can be laid out in. Whether the
/// fitting size is still asked as the window changes size shows only in
/// SwiftUI's own window: Tests/window_zoom_pace.py counts it there.
/// Nothing reaches the screen.
@MainActor
final class SceneSlotSizingTests: XCTestCase {
    private var windows: [NSWindow] = []
    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        super.tearDown()
    }

    /// The slot hosted as SceneRoot hosts it, in a window never shown, with
    /// a view held by constraints deep inside, as the browser's own are.
    private func host() -> (NSHostingView<some View>, NSView) {
        _ = NSApplication.shared
        let slot = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        var parent = slot
        for _ in 0..<6 {
            let child = NSView(frame: parent.bounds)
            child.autoresizingMask = [.width, .height]
            parent.addSubview(child)
            parent = child
        }
        let inner = NSView(frame: parent.bounds)
        inner.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            inner.topAnchor.constraint(equalTo: parent.topAnchor),
            inner.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
        let host = NSHostingView(rootView: SceneRoot.Slot(slot: slot).ignoresSafeArea().frame(
            minWidth: 640,
            minHeight: 420
        ))
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 600),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        windows.append(window)
        host.layoutSubtreeIfNeeded()
        return (host, inner)
    }

    private func size(of inner: NSView, in host: NSView) -> NSSize {
        inner.convert(inner.bounds, to: host).size
    }

    func testTheBrowserFillsTheRoomAsTheWindowGrows() {
        let (host, inner) = host()
        for step in 1...10 {
            let want = NSSize(width: 900 + 60 * step, height: 600 + 34 * step)
            host.frame.size = want
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(size(of: inner, in: host).width, want.width, accuracy: 0.5)
            XCTAssertEqual(size(of: inner, in: host).height, want.height, accuracy: 0.5)
        }
    }

    func testNoSmallerThanABrowserCanBeLaidOutIn() {
        let (host, inner) = host()
        host.frame.size = NSSize(width: 300, height: 200)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(size(of: inner, in: host).width, 640, accuracy: 0.5)
        XCTAssertEqual(size(of: inner, in: host).height, 420, accuracy: 0.5)
    }
}
