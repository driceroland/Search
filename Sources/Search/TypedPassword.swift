import AppKit
import SwiftUI

/// The password box of Settings › Passwords › Add, with an eye beside it:
/// dots until the eye is pressed, and dots again when it is pressed again or
/// the form closes. Showing what you are typing yourself asks nothing of
/// Touch ID — nothing kept is being read, it is what your own fingers just
/// put there — while a saved password's Show still asks the Mac who you are
/// (PasswordsPanel.Account).
struct TypedPasswordBox: View {
    @Binding var password: String
    var focus: FocusState<Int?>.Binding
    var tag: Int
    var submit: () -> Void
    @State var shown = false

    var body: some View {
        ZStack(alignment: .leading) {
            if password.isEmpty {
                Text("Password").foregroundStyle(Palette.ink.opacity(0.3))
                    .padding(.leading, 10)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 4) {
                Group {
                    if shown {
                        ClearPassword(text: $password, submit: submit)
                    } else {
                        SecureField("", text: $password)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(Palette.ink)
                            .focused(focus, equals: tag)
                            .onSubmit(submit)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { toggle() } label: {
                    Image(systemName: shown ? "eye.slash" : "eye")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 20, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(shown ? "Hide password" : "Show password")
                .accessibilityLabel(shown ? "Hide password" : "Show password")
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 7)
        }
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        // Dots again whenever the box goes away (Settings closed, another
        // page picked): it never comes back showing a password in clear.
        .onDisappear { shown = false }
    }

    /// No proof asked either way: see above. The caret stays in the box.
    func toggle() {
        shown.toggle()
        if !shown {
            focus.wrappedValue = tag
        }
    }
}

/// The password in clear, once its eye is pressed. A text box of its own
/// rather than SwiftUI's TextField: that one's editor puts the Mac's Text
/// Replacements and completions into what is typed ("omw" becomes "On my
/// way!"), and a password is typed exactly or not at all. Nothing
/// spell-checks or corrects it either, and what is typed — composed accents
/// from a dead key included — is kept as it came, never normalized.
struct ClearPassword: NSViewRepresentable {
    @Binding var text: String
    var submit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field(string: text)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        field.textColor = NSColor(Palette.ink)
        field.setAccessibilityLabel("Password")
        field.delegate = context.coordinator
        // The caret goes with the eye: from the dots to here, at the end.
        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else {
                return
            }
            window.makeFirstResponder(field)
            field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        // Scalar for scalar: Swift's == takes é and e + ◌́ for the same, and
        // the box would keep the other spelling.
        if !field.stringValue.unicodeScalars.elementsEqual(text.unicodeScalars) {
            field.stringValue = text
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ClearPassword
        init(_ parent: ClearPassword) {
            self.parent = parent
        }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else {
                return
            }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else {
                return false
            }
            parent.text = control.stringValue
            parent.submit()
            return true
        }
    }

    /// A text field whose editor is its own, with everything that rewrites
    /// typing switched off. The window's shared editor is left as it is.
    final class Field: NSTextField {
        override class var cellClass: AnyClass? {
            get { Cell.self }
            set {}
        }
    }

    final class Cell: NSTextFieldCell {
        private lazy var editor: Editor = {
            let editor = Editor()
            editor.isFieldEditor = true
            editor.isRichText = false
            editor.importsGraphics = false
            return editor
        }()

        override func fieldEditor(for controlView: NSView) -> NSTextView? {
            editor
        }
    }

    /// Held off for good: AppKit sets a field editor up again each time it
    /// takes a field, from the Mac's own settings.
    final class Editor: NSTextView {
        override var isAutomaticTextReplacementEnabled: Bool {
            get { false }
            set {}
        }
        override var isAutomaticQuoteSubstitutionEnabled: Bool {
            get { false }
            set {}
        }
        override var isAutomaticDashSubstitutionEnabled: Bool {
            get { false }
            set {}
        }
        override var isAutomaticSpellingCorrectionEnabled: Bool {
            get { false }
            set {}
        }
        override var isContinuousSpellCheckingEnabled: Bool {
            get { false }
            set {}
        }
        override var isGrammarCheckingEnabled: Bool {
            get { false }
            set {}
        }
        override var isAutomaticTextCompletionEnabled: Bool {
            get { false }
            set {}
        }
        override var isAutomaticDataDetectionEnabled: Bool {
            get { false }
            set {}
        }
        override var isAutomaticLinkDetectionEnabled: Bool {
            get { false }
            set {}
        }
        override var smartInsertDeleteEnabled: Bool {
            get { false }
            set {}
        }
    }
}
