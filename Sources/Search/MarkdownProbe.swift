#if DEBUG
import AppKit
import ObjectiveC
import WebKit

/// Built-app checks for Tests/local_markdown.py. All writes require a document
/// inside this probe's own fixture directory; a normal bench has no such verb.
@MainActor
enum MarkdownProbe {
    static func run(_ request: [String: Any], in browser: Browser, _ answer: @escaping ([String: Any]) -> Void) {
        guard Store.testing,
              Store.world?.hasPrefix("markdown-ui-") == true,
              NSApp.isHidden,
              let window = browser.window,
              let root = window.contentView,
              let tab = browser.active
        else {
            answer(["error": "local-markdown needs the hidden Markdown test window"])
            return
        }
        root.layoutSubtreeIfNeeded()
        func visible<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
            guard !view.isHidden, view.alphaValue > 0 else {
                return []
            }
            if let match = view as? T {
                return [match]
            }
            return view.subviews.flatMap { visible(type, in: $0) }
        }
        let doc = tab.markdown
        let editor = visible(NSTextView.self, in: root).first { $0.accessibilityLabel() == "Markdown source" }
        let page = visible(WKWebView.self, in: root).first {
            !$0.bounds.isEmpty && !root.bounds.intersection($0.convert($0.bounds, to: root)).isEmpty &&
            (doc == nil ? $0 === tab.built : $0.navigationDelegate is LocalMarkdownPreview.Coordinator)
        }
        func paneFrame(_ view: NSView?) -> [CGFloat]? {
            guard let view else {
                return nil
            }
            let rect = view.convert(view.bounds, to: root)
            return [rect.minX, rect.width]
        }
        switch request["action"] as? String {
        case "setting":
            guard let enabled = request["enabled"] as? Bool else {
                answer(["error": "setting needs enabled"])
            return
            }
            Shared.prefs.localMarkdown = enabled
            answer(["enabled": Shared.prefs.localMarkdown])
        case "sample":
            // Keep multi-megabyte documents out of the timing socket. Inspect
            // the mounted page, including decoded images, without forcing layout.
            var state: [String: Any] = [
                "file": tab.address?.lastPathComponent ?? "",
                "document": doc != nil,
                "focused": editor != nil && window.firstResponder === editor,
            ]
            state["failure"] = tab.failure
            guard let page else {
                answer(state)
            return
            }
            page.evaluateJavaScript("""
                (() => {
                  const body = document.body;
                  if (!body) return {};
                  const images = [...document.images].filter(i => i.complete && i.naturalWidth > 0);
                  return {scheme: location.protocol, heading: body.querySelector('h1')?.textContent || '',
                          tail: (body.textContent || '').slice(-128).trimEnd(),
                          rows: body.querySelectorAll('table tr').length,
                          blocks: body.querySelectorAll('pre code').length,
                          figures: body.querySelectorAll('figure').length,
                          images: images.length, disclosures: body.querySelectorAll('figure details').length,
                          errors: [...body.querySelectorAll('figcaption')].filter(c => c.textContent.includes('Couldn’t render')).length};
                })()
                """) { result, _ in
                state["dom"] = result as? [String: Any]
                answer(state)
            }
        case "file-menu":
            guard let menu = NSApp.mainMenu?.item(withTitle: "File")?.submenu else {
                answer(["error": "no File menu"])
                return
            }
            menu.delegate?.menuNeedsUpdate?(menu)
            let item = menu.item(withTitle: "Save As…")
            answer(["available": item?.isEnabled == true && item?.isHidden == false])
        case "state":
            var state: [String: Any] = [
                "world": Store.world ?? "",
                "home": Store.folder.path,
                "enabled": browser.prefs.localMarkdown,
                "document": doc != nil,
                "address": tab.address?.absoluteString ?? "",
                "appearance": window.effectiveAppearance
                .bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "dark" : "light",
            ]
            if let doc {
                state["text"] = doc.text
                state["url"] = doc.url.path
                state["dirty"] = doc.isDirty
                state["editing"] = doc.isEditing
                state["fullWidth"] = doc.fullWidth
                state["editor"] = editor?.string
                state["sourceFrame"] = paneFrame(editor?.enclosingScrollView)
                state["previewFrame"] = paneFrame(page)
                state["focusedEditor"] = editor != nil && window.firstResponder === editor
                state["responder"] = window.firstResponder.map { String(describing: type(of: $0)) } ?? ""
                state["fieldShowing"] = browser.fieldShowing
                state["tabID"] = tab.id.uuidString
            }
            answer(state)
        case "page":
            // The preview is a different WKWebView from the ordinary tab's.
            // Ask the view actually mounted in the browser's content area.
            guard let page else {
                answer(["error": "no mounted web view"])
                return
            }
            page.evaluateJavaScript("""
                (() => {
                  const column = document.querySelector('main');
                  const rect = column?.getBoundingClientRect();
                  const viewport = document.documentElement.clientWidth;
                  return {
                    heading: document.querySelector('h1')?.textContent || '',
                    text: document.body?.innerText || '',
                    table: document.querySelectorAll('table tr').length,
                    width: rect?.width ?? 0,
                    left: rect?.left ?? 0,
                    right: rect ? viewport - rect.right : 0,
                    viewport,
                    scrollWidth: document.documentElement.scrollWidth,
                    fullWidth: !!column && getComputedStyle(column).maxInlineSize === 'none',
                    dark: matchMedia('(prefers-color-scheme: dark)').matches
                  };
                })()
                """) { value, error in
                answer((value as? [String: Any]) ?? ["error": error?.localizedDescription ?? "page has no DOM"])
            }
        default:
            let fixtures = Store.folder.appendingPathComponent("markdown-fixtures", isDirectory: true)
                .resolvingSymlinksInPath()
            guard let doc,
                  doc.url.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path == fixtures
                  .standardizedFileURL.path
            else {
                answer(["error": "active document is not a probe fixture"])
                return
            }
            switch request["action"] as? String {
            case "editing":
                let label = request["on"] as? Bool == true ? "Edit" : "Preview"
                for control in visible(NSSegmentedControl.self, in: root) {
                    let labels = (0..<control.segmentCount).map { control.label(forSegment: $0) }
                    if labels == ["Preview", "Edit"], let index = labels.firstIndex(of: label) {
                        control.selectedSegment = index
                        answer([
                            "pressed": control.sendAction(control.action, to: control.target),
                            "control": "NSSegmentedControl",
                        ])
                        return
                    }
                }
                let pressed = press(kAXRadioButtonRole, named: label, in: window)
                answer(["pressed": pressed, "control": "accessibility"])
                return
            case "width":
                answer(["pressed": press(kAXCheckBoxRole, named: "Full Width", in: window)])
                return
            case "toolbar-save":
                answer(["pressed": press(kAXButtonRole, named: "Save", in: window)])
                return
            case "divider":
                var ancestor = editor?.superview
                while let view = ancestor {
                    if let split = view as? NSSplitView,
                       split.isVertical,
                       split.arrangedSubviews.count == 2,
                       let editor,
                       editor.isDescendant(of: split.arrangedSubviews[0]),
                       let page,
                       page.isDescendant(of: split.arrangedSubviews[1]) {
                        let fraction: CGFloat = request["moreSource"] as? Bool == true ? 0.60 : 0.40
                        let position = round(split.bounds.width * fraction)
                        split.setPosition(position, ofDividerAt: 0)
                        answer(["moved": true, "position": position])
                        return
                    }
                    ancestor = view.superview
                }
                answer(["moved": false])
                return
            case "focus":
                guard let editor else {
                    answer(["error": "no mounted source editor"])
                return
                }
                answer(["focused": window.makeFirstResponder(editor)])
                return
            case "append", "undo", "redo":
                guard let editor, doc.isEditing, window.firstResponder === editor else {
                    answer(["error": "source editor does not have the keyboard"])
                    return
                }
                if request["action"] as? String == "append", let text = request["text"] as? String {
                    editor.breakUndoCoalescing()
                    editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
                    editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                    editor.breakUndoCoalescing()
                } else {
                    let redo = request["action"] as? String == "redo"
                    let flags: NSEvent.ModifierFlags = redo ? [.command, .shift] : .command
                    guard let event = NSEvent.keyEvent(
                        with: .keyDown,
                        location: .zero,
                        modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber,
                        context: nil,
                        characters: redo ? "Z" : "z",
                        charactersIgnoringModifiers: "z",
                        isARepeat: false,
                        keyCode: 6
                    ),
                          ContentView.keyHooks[ObjectIdentifier(browser)]?(event) != nil,
                          window.firstResponder?.tryToPerform(Selector(redo ? "redo:" : "undo:"), with: nil) == true
                    else {
                        answer(["error": "edit action did not reach the source responder"])
                        return
                    }
                }
            case "save", "cancel", "cancel-close", "cancel-reload":
                answer(shortcut(request["action"] as? String ?? "", in: browser, window: window))
                return
            case "menu-cancel":
                guard let menu = NSApp.mainMenu?.item(withTitle: "File")?.submenu else {
                    answer(["error": "no File menu"])
                    return
                }
                menu.delegate?.menuNeedsUpdate?(menu)
                guard let item = menu.item(withTitle: "Save As…"), !item.isHidden, item.isEnabled else {
                    answer(["error": "no enabled File > Save As… in \(menu.items.map(\.title))"])
                    return
                }
                var result = cancelling(NSSavePanel(), selector: #selector(NSSavePanel.runModal)) {
                    menu.performActionForItem(at: menu.index(of: item))
                    return true
                }
                result["key"] = item.keyEquivalent.lowercased()
                result["commandShift"] = item.keyEquivalentModifierMask == [.command, .shift] ||
                    (item.keyEquivalent == "S" && item.keyEquivalentModifierMask == .command)
                answer(result)
                return
            default:
                answer(["error": "unknown local-markdown action"])
            return
            }
            answer(["ok": true])
        }
    }

    /// SwiftUI draws some controls itself. Query only this process's own AX
    /// window, where even a hidden SwiftUI checkbox has a role and press action.
    private static func press(_ role: String, named label: String, in window: NSWindow) -> Bool {
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
        }
        func find(_ element: AXUIElement) -> Bool {
            let actualRole = attribute(element, kAXRoleAttribute) as? String
            if actualRole == role, [kAXTitleAttribute, kAXDescriptionAttribute].contains(where: {
attribute(
    element,
    $0
) as? String == label
}) {
                return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
            }
            guard actualRole != "AXWebArea" else {
                return false
            }
            return (attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).contains(where: find)
        }
        let app = AXUIElementCreateApplication(getpid())
        guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement],
              let target = windows.first(where: { attribute($0, kAXTitleAttribute) as? String == window.title })
        else {
            return false
        }
        return find(target)
    }

    /// The same hook as Bench keyeq, without transferring focus to a web page.
    private static func shortcut(_ action: String, in browser: Browser, window: NSWindow) -> [String: Any] {
        let key = action == "cancel-close" ? "w" : action == "cancel-reload" ? "r" : "s"
        let flags: NSEvent.ModifierFlags = action == "cancel" ? [.command, .shift] : .command
        guard let take = ContentView.keyHooks[ObjectIdentifier(browser)],
              let event = NSEvent.keyEvent(
                  with: .keyDown,
                  location: .zero,
                  modifierFlags: flags,
                  timestamp: ProcessInfo.processInfo.systemUptime,
                  windowNumber: window.windowNumber,
                  context: nil,
                  characters: key,
                  charactersIgnoringModifiers: key,
                  isARepeat: false,
                  keyCode: Bench.keyCode(for: Character(key))
              )
        else {
            return ["error": "window shortcut hook unavailable"]
        }
        if action == "cancel" {
            return cancelling(NSSavePanel(), selector: #selector(NSSavePanel.runModal)) { take(event) == nil }
        }
        return cancelling(NSAlert(), selector: #selector(NSAlert.runModal)) { take(event) == nil }
    }

    /// Supply Cancel before the dialog orders a window in.
    private static func cancelling(_ exemplar: NSObject, selector: Selector, perform: () -> Bool) -> [String: Any] {
        guard let panelClass = object_getClass(exemplar),
              let method = class_getInstanceMethod(panelClass, selector) else {
                  return ["error": "no modal dialog"]
              }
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
