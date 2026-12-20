import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Settings › Passwords › Add: the password box's eye. Dots by default; the
/// eye shows what is being typed without asking Touch ID; in clear, nothing
/// rewrites the typing (Text Replacements, completion, spelling); and what is
/// typed, accents composed by a dead key included, reaches the form exactly.
/// Rendered offscreen in an NSHostingView in a window never put on screen.
@MainActor
final class TypedPasswordTests: XCTestCase {
    private var window: NSWindow?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        window?.makeFirstResponder(nil)
        window?.contentView = nil
        window = nil
        try await super.tearDown()
    }

    private final class Typed: ObservableObject { @Published var password = "" }

    private struct Host: View {
        @ObservedObject var typed: Typed
        var shown: Bool
        @FocusState private var focus: Int?
        var body: some View {
            TypedPasswordBox(password: $typed.password, focus: $focus, tag: 2, submit: {}, shown: shown)
                .frame(width: 300)
        }
    }

    private func render(_ typed: Typed, shown: Bool) async throws -> NSView {
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 320, height: 60),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Host(typed: typed, shown: shown))
        host.frame = window.contentView!.bounds
        window.contentView!.addSubview(host)
        self.window = window
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 150_000_000)
        return host
    }

    private func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }

    private func clear(in view: NSView) -> [ClearPassword.Field] {
        all(ClearPassword.Field.self, in: view)
    }

    func testThePasswordIsHiddenUntilTheEyeIsPressed() async throws {
        let typed = Typed()
        typed.password = "hunter22"
        let host = try await render(typed, shown: false)
        XCTAssertEqual(all(NSSecureTextField.self, in: host).count, 1)
        XCTAssertTrue(clear(in: host).isEmpty)
    }

    /// With the eye pressed: the password in clear, exactly, and no one
    /// asked — not Touch ID, not the Mac's password — to show it, nor to type
    /// on in clear. (The press itself is a SwiftUI button, which an offscreen
    /// window of an inactive test never delivers a click to.)
    func testTheEyeShowsWhatIsTypedWithoutAskingTouchID() async throws {
        let before = Vault.proofsAsked
        let typed = Typed()
        typed.password = "Mo\u{308}tley-\u{E9}"
        let host = try await render(typed, shown: true)
        let field = try XCTUnwrap(clear(in: host).first, "shown")
        XCTAssertEqual(Array(field.stringValue.unicodeScalars), Array(typed.password.unicodeScalars))
        XCTAssertTrue(all(NSSecureTextField.self, in: host).isEmpty)
        XCTAssertTrue(window!.makeFirstResponder(field))
        let editor = try XCTUnwrap(window!.firstResponder as? NSTextView)
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(Array(typed.password.unicodeScalars), Array("Mo\u{308}tley-\u{E9}!".unicodeScalars))
        XCTAssertEqual(Vault.proofsAsked, before, "showing your own typing asks no one")
    }

    func testNothingRewritesAPasswordTypedInClear() async throws {
        let typed = Typed()
        let host = try await render(typed, shown: true)
        let field = try XCTUnwrap(clear(in: host).first)
        let editor = try XCTUnwrap(field.cell?.fieldEditor(for: field))
        XCTAssertFalse(editor.isAutomaticTextReplacementEnabled)
        XCTAssertFalse(editor.isAutomaticTextCompletionEnabled)
        XCTAssertFalse(editor.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(editor.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(editor.isAutomaticDashSubstitutionEnabled)
        XCTAssertFalse(editor.isContinuousSpellCheckingEnabled)
    }

    /// A dead key (⌥u then u, or AZERTY's ¨ then u) hands the field one
    /// composed character: it reaches the form as that character, in clear
    /// and in dots alike, and a decomposed spelling stays decomposed.
    func testAccentsTypedReachTheFormExactly() async throws {
        for shown in [true, false] {
            let typed = Typed()
            let host = try await render(typed, shown: shown)
            let field: NSTextField = shown ? try XCTUnwrap(clear(in: host).first)
                : try XCTUnwrap(all(NSSecureTextField.self, in: host).first)
            XCTAssertTrue(window!.makeFirstResponder(field))
            let editor = try XCTUnwrap(window!.firstResponder as? NSTextView)
            for piece in ["M", "\u{FC}", "ller-", "e\u{308}", "\u{EF}\u{E9}"] {
                editor.insertText(piece, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            try await Task.sleep(nanoseconds: 100_000_000)
            XCTAssertEqual(
                Array(typed.password.unicodeScalars),
                Array("M\u{FC}ller-e\u{308}\u{EF}\u{E9}".unicodeScalars),
                shown ? "in clear" : "in dots"
            )
            window!.makeFirstResponder(nil)
        }
    }

    func testAKeptPasswordIsTheSameOnlyScalarForScalar() {
        XCTAssertTrue(Vault.same("Mötörhëäd", "Mötörhëäd"))
        XCTAssertFalse(
            Vault.same("\u{E9}t\u{E9}", "e\u{301}te\u{301}"),
            "é typed and é pasted are two passwords to a site"
        )
        for password in [
            "Mötörhëäd-ïüé",
            "Mo\u{308}to\u{308}rhe\u{308}a\u{308}d",
            "naïve çà ñ ß œ Ł ø €",
            "🔑 pässwörd",
        ] {
            let data = try! XCTUnwrap(Vault.encoded(password))
            XCTAssertEqual(Array(data), Array(password.utf8))
            XCTAssertEqual(Vault.decoded(data).map { Array($0.unicodeScalars) }, Array(password.unicodeScalars))
        }
    }
}
