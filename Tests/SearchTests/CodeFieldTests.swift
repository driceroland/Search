import AppKit
import WebKit
import XCTest
@testable import Search

/// One-time codes from Messages and Mail offered in pages (#2891), with
/// AppKit's walk over the whole window for password fields still off.
///
/// AppKit reads its defaults once a process, so each case is a process of
/// its own: this bundle's `testAsAppKitSeesIt`, started with the defaults to
/// register.
@MainActor
final class CodeFieldTests: XCTestCase {
    /// A field that counts how often AppKit walks the key views from it.
    private final class Field: NSTextField {
        var walks = 0
        override var previousValidKeyView: NSView? { walks += 1; return nil }
        override var nextValidKeyView: NSView? { walks += 1; return nil }
    }

    /// What one process saw: how often the walk ran as a field took the
    /// keys, and whether AppKit would go on to offer a delivered code in a
    /// page and in a native field.
    private struct Seen: Codable, Equatable {
        var walked: Bool
        var page: Bool
        var field: Bool
    }

    func testPagesAreOfferedCodesAndTheWalkStaysOff() throws {
        let seen = try run(SearchApp.fieldDefaults(codes: true))
        XCTAssertFalse(seen.walked, "The walk over the window's views is back")
        XCTAssertTrue(seen.page, "AppKit doesn't look for a field in the page")
        XCTAssertFalse(seen.field, "Search's own fields are offered codes")
    }

    func testOffNothingChanges() {
        XCTAssertEqual(SearchApp.fieldDefaults(codes: false), ["NSAutoFillHeuristicsEnabled": false])
    }

    /// What the two keys are for: AppKit by itself walks; the guess off
    /// alone takes the codes away with the walk. If this fails, a macOS has
    /// changed how it reads them, and the keys are worth another look.
    /// (Codes with neither key set aren't looked at: macOS answers that by
    /// the app, and no for its own `xctest`.)
    func testWhatEachKeyDoes() throws {
        XCTAssertTrue(try run([:]).walked)
        XCTAssertEqual(try run(["NSAutoFillHeuristicsEnabled": false]), Seen(walked: false, page: false, field: false))
    }

    private func run(_ defaults: [String: Bool]) throws -> Seen {
        guard #available(macOS 26, *) else { throw XCTSkip("macOS offers other browsers codes from 26 on") }
        let runner = URL(fileURLWithPath: ProcessInfo.processInfo.arguments[0])
        try XCTSkipUnless(runner.lastPathComponent == "xctest", "Needs the xctest runner to start a second process")
        let answer = FileManager.default.temporaryDirectory.appendingPathComponent("codes-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: answer) }
        let given = String(decoding: try JSONEncoder().encode(defaults), as: UTF8.self)
        let child = Process()
        child.executableURL = runner
        child.arguments = ["-XCTest", "SearchTests.CodeFieldTests/testAsAppKitSeesIt", Bundle(for: Self.self).bundlePath]
        child.environment = ProcessInfo.processInfo.environment.merging(
            ["CODE_FIELD_DEFAULTS": given, "CODE_FIELD_ANSWER": answer.path]) { $1 }
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        try child.run()
        child.waitUntilExit()
        return try JSONDecoder().decode(Seen.self, from: Data(contentsOf: answer))
    }

    /// Not a test of its own: the process `run` starts.
    func testAsAppKitSeesIt() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let given = environment["CODE_FIELD_DEFAULTS"], let answer = environment["CODE_FIELD_ANSWER"] else {
            throw XCTSkip("Only as the process CodeFieldTests starts")
        }
        UserDefaults.standard.register(defaults: try JSONDecoder().decode([String: Bool].self, from: Data(given.utf8)))
        _ = NSApplication.shared

        // Never ordered in: a window is all a field needs to take the keys.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let field = Field(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        window.contentView?.addSubview(field)
        XCTAssertTrue(window.makeFirstResponder(field))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))

        // The look itself, on a controller of our own told codes have come,
        // up to where it would ask a client for its caret to offer one at.
        // Neither the Mac's messages nor its codes are asked for.
        let controller = try XCTUnwrap(NSClassFromString("NSAutoFillHeuristicController") as? NSObject.Type)
        let look = NSSelectorFromString("_showOrHideAutoFillForCurrentTextInputContextIfAppropriate")
        let context = try XCTUnwrap(class_getClassMethod(controller, NSSelectorFromString("_inputContext")))
        let caret = try XCTUnwrap(class_getInstanceMethod(
            controller, NSSelectorFromString("_selectedTextRectAndRangeForTextInputContext:completion:")))
        var client: NSTextInputContext?
        var asked = false
        let gives: @convention(block) (UnsafeRawPointer) -> NSTextInputContext? = { _ in client }
        let asks: @convention(block) (UnsafeRawPointer, UnsafeRawPointer?, UnsafeRawPointer?) -> Void = { _, _, _ in asked = true }
        method_setImplementation(context, imp_implementationWithBlock(gives))
        method_setImplementation(caret, imp_implementationWithBlock(asks))
        let own = controller.init()
        own.setValue(true, forKey: "_hasDeliveredOneTimeCodesForAutoFill")
        func offered(in view: NSTextInputClient) -> Bool {
            client = NSTextInputContext(client: view)
            asked = false
            own.perform(look)
            return asked
        }
        let page = try XCTUnwrap(WKWebView() as AnyObject as? NSTextInputClient)
        let editor = NSTextView()
        editor.isFieldEditor = true
        let seen = Seen(walked: field.walks > 0, page: offered(in: page), field: offered(in: editor))
        try JSONEncoder().encode(seen).write(to: URL(fileURLWithPath: answer))
    }
}
