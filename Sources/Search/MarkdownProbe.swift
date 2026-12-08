#if DEBUG
import AppKit
import ObjectiveC
import WebKit

/// Built-app checks for Tests/local_markdown.py. All writes require a document
/// inside this probe's own fixture directory; a normal bench has no such verb.
@MainActor
enum MarkdownProbe {
    static func run(_ request: [String: Any], in browser: Browser, _ answer: @escaping ([String: Any]) -> Void) {
        guard Store.testing, Store.world?.hasPrefix("markdown-ui-") == true, NSApp.isHidden,
              let window = browser.window, let root = window.contentView, let tab = browser.active else {
            answer(["error": "local-markdown needs the hidden Markdown test window"]); return
        }
        root.layoutSubtreeIfNeeded()
        func visible<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
            guard !view.isHidden, view.alphaValue > 0 else { return [] }
            if let match = view as? T { return [match] }
            return view.subviews.flatMap { visible(type, in: $0) }
        }
        let doc = tab.markdown
        let editor = visible(NSTextView.self, in: root).first { $0.accessibilityLabel() == "Markdown source" }
        switch request["action"] as? String {
        case "state":
            var state: [String: Any] = [
                "world": Store.world ?? "", "home": Store.folder.path,
                "enabled": Store.settings.bool(forKey: "markdown.local"),
                "document": doc != nil, "address": tab.address?.absoluteString ?? "",
                "appearance": window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "dark" : "light"
            ]
            if let doc {
                state["text"] = doc.text
                state["url"] = doc.url.path
                state["dirty"] = doc.isDirty
                state["editing"] = doc.isEditing
                state["fullWidth"] = doc.fullWidth
                state["editor"] = editor?.string
                state["focusedEditor"] = editor != nil && window.firstResponder === editor
                state["responder"] = window.firstResponder.map { String(describing: type(of: $0)) } ?? ""
                state["fieldShowing"] = browser.fieldShowing
                state["tabID"] = tab.id.uuidString
            }
            answer(state)
        case "page":
            // The preview is a different WKWebView from the ordinary tab's.
            // Ask the view actually mounted in the browser's content area.
            let pages = visible(WKWebView.self, in: root).filter {
                !$0.bounds.isEmpty && !root.bounds.intersection($0.convert($0.bounds, to: root)).isEmpty &&
                (doc == nil ? $0 === tab.built : $0.navigationDelegate is LocalMarkdownPreview.Coordinator)
            }
            guard let page = pages.max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) else {
                answer(["error": "no mounted web view"]); return
            }
            page.evaluateJavaScript("""
                (() => ({
                  heading: document.querySelector('h1')?.textContent || '',
                  text: document.body?.innerText || '',
                  table: document.querySelectorAll('table tr').length,
                  width: document.querySelector('h1')?.getBoundingClientRect().width || 0,
                  fullWidth: !!document.body && getComputedStyle(document.body).maxWidth === 'none',
                  dark: matchMedia('(prefers-color-scheme: dark)').matches
                }))()
                """) { value, error in
                answer((value as? [String: Any]) ?? ["error": error?.localizedDescription ?? "page has no DOM"])
            }
        default:
            let fixtures = Store.folder.appendingPathComponent("markdown-fixtures", isDirectory: true).resolvingSymlinksInPath()
            guard let doc, doc.url.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path == fixtures.standardizedFileURL.path else {
                answer(["error": "active document is not a probe fixture"]); return
            }
            switch request["action"] as? String {
            case "editing":
                let label = request["on"] as? Bool == true ? "Edit" : "Preview"
                for control in visible(NSSegmentedControl.self, in: root) {
                    let labels = (0..<control.segmentCount).map { control.label(forSegment: $0) }
                    if labels == ["Preview", "Edit"], let index = labels.firstIndex(of: label) {
                        control.selectedSegment = index
                        answer(["pressed": control.sendAction(control.action, to: control.target), "control": "NSSegmentedControl"])
                        return
                    }
                }
                answer(["pressed": pressMode(label, in: root), "control": "accessibility"])
                return
            case "width": doc.fullWidth = request["full"] as? Bool == true
            case "focus":
                guard let editor else { answer(["error": "no mounted source editor"]); return }
                answer(["focused": window.makeFirstResponder(editor)]); return
            case "append", "undo", "redo":
                guard let editor, doc.isEditing, window.firstResponder === editor else {
                    answer(["error": "source editor does not have the keyboard"]); return
                }
                if request["action"] as? String == "append", let text = request["text"] as? String {
                    editor.breakUndoCoalescing()
                    editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
                    editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                    editor.breakUndoCoalescing()
                } else if request["action"] as? String == "undo", editor.undoManager?.canUndo == true {
                    editor.undoManager?.undo()
                } else if request["action"] as? String == "redo", editor.undoManager?.canRedo == true {
                    editor.undoManager?.redo()
                } else {
                    answer(["error": "edit action unavailable"]); return
                }
            case "save", "cancel", "cancel-close", "cancel-reload":
                answer(shortcut(request["action"] as? String ?? "", in: browser, window: window))
                return
            default: answer(["error": "unknown local-markdown action"]); return
            }
            answer(["ok": true])
        }
    }

    /// Some macOS versions draw the segments in SwiftUI. Press only a child
    /// of the control offering both modes; everything is local to this view.
    private static func pressMode(_ label: String, in root: NSView) -> Bool {
        var seen = Set<ObjectIdentifier>()
        func press(in node: NSAccessibilityProtocol) -> Bool {
            guard !(node is WKWebView), !(node is NSTextView),
                  seen.insert(ObjectIdentifier(node)).inserted else { return false }
            let children = (node.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityProtocol }
            let labels = children.map { $0.accessibilityLabel() ?? $0.accessibilityTitle() ?? "" }
            if labels.contains("Preview"), labels.contains("Edit"), let index = labels.firstIndex(of: label) {
                return children[index].accessibilityPerformPress()
            }
            return children.contains(where: press)
        }
        return press(in: root)
    }

    /// The same hook as Bench keyeq, without transferring focus to a web page.
    private static func shortcut(_ action: String, in browser: Browser, window: NSWindow) -> [String: Any] {
        let key = action == "cancel-close" ? "w" : action == "cancel-reload" ? "r" : "s"
        let flags: NSEvent.ModifierFlags = action == "cancel" ? [.command, .shift] : .command
        guard let take = ContentView.keyHooks[ObjectIdentifier(browser)],
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, characters: key, charactersIgnoringModifiers: key,
                                           isARepeat: false, keyCode: Bench.keyCode(for: Character(key))) else {
            return ["error": "window shortcut hook unavailable"]
        }
        if action == "cancel" {
            return cancelling(NSSavePanel(), selector: #selector(NSSavePanel.runModal)) { take(event) == nil }
        }
        return cancelling(NSAlert(), selector: #selector(NSAlert.runModal)) { take(event) == nil }
    }

    /// Count and identify the actual dialog, then supply Cancel before it
    /// orders a window in. Restore its implementation before the reply.
    private static func cancelling(_ exemplar: NSObject, selector: Selector, perform: () -> Bool) -> [String: Any] {
        guard let panelClass = object_getClass(exemplar),
              let method = class_getInstanceMethod(panelClass, selector) else { return ["error": "no modal dialog"] }
        let original = method_getImplementation(method)
        var dialogs = [String]()
        let cancel: @convention(block) (NSObject) -> Int = { dialog in
            if let alert = dialog as? NSAlert {
                dialogs.append(alert.messageText)
                guard let index = alert.buttons.firstIndex(where: { $0.title == "Cancel" }) else {
                    return NSApplication.ModalResponse.abort.rawValue
                }
                return NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + index
            }
            dialogs.append((dialog as? NSSavePanel)?.title ?? "")
            return NSApplication.ModalResponse.cancel.rawValue
        }
        let replacement = imp_implementationWithBlock(cancel)
        // Replace on the concrete picker class, even if runModal is inherited.
        class_replaceMethod(panelClass, selector, replacement, method_getTypeEncoding(method))
        defer {
            class_replaceMethod(panelClass, selector, original, method_getTypeEncoding(method))
            imp_removeBlock(replacement)
        }
        let handled = perform()
        return ["handled": handled, "dialogs": dialogs]
    }
}
#endif
