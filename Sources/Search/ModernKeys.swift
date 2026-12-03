import AppKit

/// The page shortcuts listed in Settings and in the keyboard reference.
@MainActor
enum ModernKeys {
    struct Binding {
        let keys: [String]
        let title: String
        let run: (Browser) -> Void

        init(_ keys: [String], _ title: String, _ run: @escaping (Browser) -> Void) {
            self.keys = keys
            self.title = title
            self.run = run
        }
    }

    static let bindings: [Binding] = [
        Binding(["J", "↓"], "Next tab") { $0.stepKeepingSelection(1) },
        Binding(["K", "↑"], "Previous tab") { $0.stepKeepingSelection(-1) },
        Binding(["D"], "Close tab") { $0.closeFront() },
        Binding(["Z"], "Undo last tab close or move") {
            if $0.canUndoMove { $0.undoMove() }
            else if $0.canUndoClose { $0.undoClose() }
        },
        Binding(["["], "Go back") { $0.back() },
        Binding(["]"], "Go forward") { $0.forward() },
        Binding(["/", "Space"], "Open search in a new tab") { $0.launch() },
        Binding(["L"], "Copy page address") { $0.copyAddress() },
        Binding(["B"], "Bookmark this page") { $0.bookmarkCurrent() },
        Binding(["X"], "Select or deselect this tab") { $0.toggleCurrentTabSelection() },
        Binding(["V"], "Enter or leave Split View") { $0.splitKey() },
        Binding(["M"], "Move tab…") { $0.showMovePageMenu() },
        Binding(["W"], "Create a space (Spaces on)") { $0.askForSpace() },
        Binding(["Q"], "Go to home space (Spaces on)") { $0.switchSpace(to: Profiles.shared.profile($0.profileID).home) },
        Binding(["F"], "Enter or leave Focus mode") { browser in
            browser.pageFocusMode.toggle()
            if browser.pageFocusMode { browser.announce("Focus mode · Press F or Escape to leave") }
        },
        Binding(["O"], "Float video") { $0.toggleFloat() },
        Binding(["E"], "Show pinned extensions") { $0.showPinnedExtensionsMenu() },
        Binding(["P"], "Open passwords") { $0.managing = true },
        Binding(["C"], "Show single-key shortcuts") { $0.showModernKeyReference() },
        Binding(["A"], AI.shipped ? "Ask about this page" : "Ask about this page (AI unavailable in this build)") { $0.askAboutPage() },
        Binding(["S"], AI.shipped ? "Summarize page" : "Summarize page (AI unavailable in this build)") { $0.summarizePage() },
    ]

    private static let byKey = Dictionary(uniqueKeysWithValues: bindings.flatMap { binding in
        binding.keys.map { ($0.lowercased(), binding) }
    })

    static func binding(for event: NSEvent, in browser: Browser) -> Binding? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key: String
        switch event.keyCode {
        case 125, 126:
            guard flags.subtracting([.numericPad, .function]).isEmpty else { return nil }
            key = event.keyCode == 125 ? "↓" : "↑"
        default:
            guard flags.isEmpty, let character = event.characters else { return nil }
            key = character == " " ? "space" : character
        }
        return binding(for: key, in: browser)
    }

    enum Mode: Equatable {
        case off, focus, browsing(spaces: Bool, split: Bool)

        @MainActor init(_ browser: Browser) {
            self = browser.pageFocusMode ? .focus : .browsing(
                spaces: browser.showsSpaces, split: browser.prefs.splitView && browser.active?.bench != true)
        }

        func allows(_ key: String) -> Bool {
            switch self {
            case .off: return false
            case .focus: return key == "f"
            case let .browsing(spaces, split):
                switch key {
                case "q", "w": return spaces
                case "v": return split
                case "a", "s": return AI.shipped
                default: return true
                }
            }
        }

        @MainActor var keys: [String] { ModernKeys.byKey.keys.filter(allows) }
    }

    static func binding(for key: String, in browser: Browser) -> Binding? {
        guard let binding = byKey[key], Mode(browser).allows(key) else { return nil }
        return binding
    }

    static func availableKeys(in browser: Browser) -> Set<String> {
        Set(Mode(browser).keys)
    }

    static func browser(for page: PageView) -> Browser? {
        guard let window = page.window, NSApp.keyWindow == nil || NSApp.keyWindow === window,
              window.firstResponder === page, window.sheetParent == nil,
              window.attachedSheet == nil, NSApp.modalWindow == nil, !ShortcutStore.shared.recording,
              let browser = Browsers.browser(for: window), !browser.isPopup, browser.prefs.singleKeyNavigation,
              browser.allowsTabSwitcher, !browser.tabSwitcher.active, !browser.fieldShowing,
              !browser.finding, !browser.snapping, !browser.newsShowing, !browser.iphoneAsking,
              browser.assisting == nil, let tab = browser.active, tab.built === page, !tab.immersed,
              PointerLock.shared.page !== page, page.fullscreenState == .notInFullscreen else { return nil }
        return browser
    }

    // Registered in the main document at its start, before a site's capture listeners.
    // Frame events stay inside their own document. A closed shadow tree retargets to
    // its host; :focus-within also covers a closed shadow rooted on the body itself.
    static let pageScript = """
    window.addEventListener('keydown', e => {
      const state = globalThis.__searchModernKeys;
      if (!state?.keys.size || !e.isTrusted || e.isComposing || e.defaultPrevented || e.metaKey ||
          e.ctrlKey || e.shiftKey || e.altKey || e.getModifierState('CapsLock')) return;
      const key = e.key === ' ' ? 'space' : e.key === 'ArrowDown' ? '↓' : e.key === 'ArrowUp' ? '↑' : e.key;
      if (!state.keys.has(key)) return;
      const body = document.body, root = document.documentElement;
      const background = node => node === body || node === root;
      if (!body || !background(e.composedPath()[0]) || !background(document.activeElement) ||
          document.designMode === 'on' || body.isContentEditable || root.matches(':focus-within') ||
          body.hasAttribute('aria-activedescendant') || body.getAttribute('role') === 'textbox') return;
      e.preventDefault();
      e.stopImmediatePropagation();
      if (!e.repeat) window.webkit.messageHandlers.officeForms.postMessage({kind: 'navigationKey', key, revision: state.revision});
    }, true);
    """
}
