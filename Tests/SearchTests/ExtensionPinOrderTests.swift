import AppKit
import SwiftUI
import XCTest
@testable import Search

@available(macOS 15.4, *)
@MainActor
final class ExtensionPinOrderTests: XCTestCase {
    private var windows: [NSWindow] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        windows.removeAll()
        try await super.tearDown()
    }

    func testNoOrderYetIsTheInstallOrder() {
        XCTAssertEqual(Extensions.ordered(["a", "b", "c"], by: []), ["a", "b", "c"])
    }

    func testTheOrderFirstThenTheOnesItDoesntHold() {
        XCTAssertEqual(Extensions.ordered(["a", "b", "c", "d"], by: ["c", "a"]), ["c", "a", "b", "d"])
    }

    func testIdsNoLongerPinnedOrRepeatedAreLeftOut() {
        XCTAssertEqual(Extensions.ordered(["a", "b"], by: ["gone", "b", "b", "a"]), ["b", "a"])
    }

    func testMovedForwardAndBack() {
        let all = ["a", "b", "c", "d", "e"]
        XCTAssertEqual(Extensions.moving("e", to: 0, shown: all, all: all), ["e", "a", "b", "c", "d"])
        XCTAssertEqual(Extensions.moving("a", to: 2, shown: all, all: all), ["b", "c", "a", "d", "e"])
    }

    func testOneNotShownKeepsItsPlace() {
        let all = ["a", "off", "b", "c"]
        XCTAssertEqual(Extensions.moving("c", to: 0, shown: ["a", "b", "c"], all: all), ["c", "off", "a", "b"])
    }

    func testAMoveToNowhereChangesNothing() {
        let all = ["a", "b"]
        XCTAssertEqual(Extensions.moving("a", to: 0, shown: all, all: all), all)
        XCTAssertEqual(Extensions.moving("a", to: 5, shown: all, all: all), all)
        XCTAssertEqual(Extensions.moving("x", to: 1, shown: all, all: all), all)
    }

    func testPinningGoesLastAndUnpinningLeaves() {
        XCTAssertEqual(Extensions.pinning("b", true, pinned: ["a", "c"]), ["a", "c", "b"])
        XCTAssertEqual(Extensions.pinning("a", false, pinned: ["c", "a", "b"]), ["c", "b"])
    }

    func testADragMovesAndAClickPresses() async throws {
        try await dragThenClick(button: true)
    }

    func testASquareStillDragsAndTaps() async throws {
        try await dragThenClick(button: false)
    }

    private func dragThenClick(button: Bool) async throws {
        let model = Row(ids: ["a", "b", "c"])
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 200, height: 60),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RowView(model: model, button: button).frame(
            width: 200,
            height: 60,
            alignment: .topLeading
        ))
        window.orderFrontRegardless()
        windows.append(window)
        try await Task.sleep(for: .milliseconds(250))

        let third = NSPoint(x: 2 * 28 + 13, y: window.frame.height - 13)
        try await send(.leftMouseDown, at: third, in: window)
        for x in stride(from: third.x - 4, through: 6, by: -4) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: third.y), in: window)
        }
        try await send(.leftMouseUp, at: NSPoint(x: 6, y: third.y), in: window)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(model.ids, ["c", "a", "b"], "carried to the front")
        XCTAssertEqual(model.pressed, [], "a drag is no press")

        if button {
            let second = NSPoint(x: 28 + 13, y: window.frame.height - 13)
            try await send(.leftMouseDown, at: second, in: window)
            for dx in [3.0, 6, 9] {
                try await send(
                    .leftMouseDragged,
                    at: NSPoint(x: second.x + dx, y: second.y),
                    in: window
                )
            }
            try await send(.leftMouseUp, at: NSPoint(x: second.x + 9, y: second.y), in: window)
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertEqual(model.pressed, [], "a short drag let go over the button is no press")
            XCTAssertEqual(model.ids, ["c", "a", "b"])
        }

        let first = NSPoint(x: 13, y: window.frame.height - 13)
        try await send(.leftMouseDown, at: first, in: window)
        try await send(.leftMouseUp, at: first, in: window)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(model.pressed, ["c"], "a click presses the one under it")
        XCTAssertEqual(model.ids, ["c", "a", "b"])
    }

    private final class Row: ObservableObject {
        @Published var ids: [String]
        var pressed: [String] = []
        init(ids: [String]) {
            self.ids = ids
        }
    }

    private struct RowView: View {
        @ObservedObject var model: Row
        let button: Bool
        var body: some View {
            HStack(spacing: 2) {
                ForEach(Array(model.ids.enumerated()), id: \.element) { index, id in
                    square(id)
                        .modifier(
                            PinCarried(
                                index: index,
                                cells: ExtensionSlot.cells(model.ids.count),
                                button: button
                            ) { to in
                                guard let from = model.ids.firstIndex(of: id) else {
                                    return
                                }
                                model.ids.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
                            }
                        )
                }
            }
            .coordinateSpace(name: "pins")
        }

        @ViewBuilder private func square(_ id: String) -> some View {
            if button {
                SwiftUI.Button { model.pressed.append(id) } label: { Color.gray.frame(width: 26, height: 26) }
                    .buttonStyle(.plain)
            } else {
                Color.gray.frame(width: 26, height: 26).onTapGesture { model.pressed.append(id) }
            }
        }
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(30))
    }
}
