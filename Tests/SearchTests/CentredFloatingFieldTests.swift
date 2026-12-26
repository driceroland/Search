import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class CentredFloatingFieldTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testCentresTheFirstGroupAndKeepsRoomForLongerResults() {
        for height: CGFloat in [460, 800, 900, 1200] {
            for initial: CGFloat in [50, 104, 240] {
                let place = CentredFloatingField.placement(height: height, field: 50, initial: initial)
                XCTAssertEqual(place.top + initial / 2, height / 2)
                XCTAssertEqual(place.top + 50 + place.room + 14, height)
            }
        }
        let short = CentredFloatingField.placement(height: 200, field: 50, initial: 600)
        XCTAssertEqual(short.top, 14)
        XCTAssertEqual(short.room, 122)
        let tiny = CentredFloatingField.placement(height: 54, field: 50, initial: 80)
        XCTAssertEqual(tiny.top, 2)
        XCTAssertEqual(tiny.room, 0)
    }

    private final class Heights: ObservableObject {
        @Published var extras: CGFloat = 136
        @Published var showing = true
    }

    private struct Marker: NSViewRepresentable {
        let name: String
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            view.identifier = NSUserInterfaceItemIdentifier(name)
            return view
        }
        func updateNSView(_ nsView: NSView, context: Context) {}
    }

    private struct Fixture: View {
        @ObservedObject var heights: Heights
        var body: some View {
            ZStack {
                if heights.showing {
                    CentredFloatingField(width: 560) {
                        Marker(name: "field").frame(width: 560, height: 50)
                        Marker(name: "results").frame(width: 560, height: heights.extras)
                    }
                }
            }
            .frame(width: 1200, height: 800)
        }
    }

    /// The actual layout, not just its coordinate arithmetic: a changing
    /// child must not reset its cache and move the field mid-presentation.
    func testMeasuredGroupIsCentredAndTheFieldStaysPutUntilDismissed() async throws {
        _ = NSApplication.shared
        let heights = Heights()
        let host = NSHostingView(rootView: Fixture(heights: heights))
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1200, height: 800),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }

        func frame(_ name: String) throws -> CGRect {
            func find(_ view: NSView) -> NSView? {
                if view.identifier?.rawValue == name { return view }
                return view.subviews.lazy.compactMap(find).first
            }
            host.layoutSubtreeIfNeeded()
            let view = try XCTUnwrap(find(host))
            return view.convert(view.bounds, to: host)
        }
        func wait() async throws { try await Task.sleep(for: .milliseconds(260)) }

        try await wait()
        XCTAssertEqual(host.bounds.height, 800, accuracy: 1, "The fixture must offer actual window room")
        let first = try frame("field")
        XCTAssertEqual(first.union(try frame("results")).midY, host.bounds.midY, accuracy: 1)
        XCTAssertEqual(first.midX, host.bounds.midX, accuracy: 1)
        XCTAssertEqual(first.width, 560, accuracy: 1)
        for height: CGFloat in [38, 250, 12, 136] {
            heights.extras = height
            try await wait()
            XCTAssertEqual(try frame("field").midY, first.midY, accuracy: 1)
        }
        heights.showing = false
        try await wait()
        heights.extras = 38
        heights.showing = true
        try await wait()
        let reopened = try frame("field")
        XCTAssertEqual(reopened.union(try frame("results")).midY, host.bounds.midY, accuracy: 1)
        XCTAssertNotEqual(reopened.midY, first.midY, "A fresh presentation centres its new first group")
    }
}
