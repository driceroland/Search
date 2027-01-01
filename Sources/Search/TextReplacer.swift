import AppKit
import WebKit

/// The words a view may still have looked up: one for each key pressed in it
/// in the last two seconds, eight at most. Keys pressed elsewhere on the page
/// or long ago don't add up to a list to try out.
struct KeyAllowance {
    static let most = 8
    static let lasts: TimeInterval = 2
    private var presses: [TimeInterval] = []

    mutating func press(at now: TimeInterval) {
        presses.append(now)
        if presses.count > Self.most { presses.removeFirst(presses.count - Self.most) }
    }

    mutating func spend(at now: TimeInterval) -> Bool {
        presses.removeAll { now - $0 > Self.lasts }
        guard !presses.isEmpty else { return false }
        presses.removeFirst()
        return true
    }
}

/// The Mac's text replacements ("omw" → "On my way!") in the boxes WebKit's
/// own text checker skips: the ones whose page set spellcheck="false", as
/// Instagram's comments and messages and Outlook on the web do. Everywhere
/// else WebKit still does it by itself (see Substitutions.swift).
///
/// A script in Search's own world keeps the word being typed, from real key
/// presses only, and asks the app what that word stands for. The answer is
/// kept in that world until Space or Return, which puts it in the box as an
/// ordinary edit: the page sees it as typing, and Undo takes it back.
///
/// The page never reaches the list. It can't post here (Search's world), it
/// can't make a key press the script believes, and what it put in the box
/// itself is never looked up. The app answers one exact word at a time, no
/// more often than keys were pressed in that view, and keeps none of them.
///
/// It asks at each letter, not at Space or Return: the answer comes back a
/// moment later, and by then a Return has already sent the message.
@MainActor
final class TextReplacer: NSObject, WKScriptMessageHandlerWithReply {
    static let name = "searchTextReplacement"
    static let shared = TextReplacer()
    /// The longest shortcut looked up. The script stops there too.
    nonisolated static let longest = 40

    /// What the app says for a word: only one that is a shortcut as written.
    nonisolated static func phrase(for word: String, in list: [String: String]) -> String? {
        guard !word.isEmpty, word.count <= longest, !word.contains(where: \.isWhitespace),
              let phrase = list[word], !phrase.isEmpty, phrase != word else { return nil }
        return phrase
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard message.world == Web.world, let word = message.body as? String,
              let web = message.webView as? PageView, web.spendKey(),
              Substitution.replacement.isOn(in: web),
              let phrase = Self.phrase(for: word, in: NSSpellChecker.shared.userReplacementsDictionary)
        else { return replyHandler(nil, nil) }
        replyHandler(phrase, nil)
    }

    static let script = #"""
    (() => {
      const handler = window.webkit?.messageHandlers?.searchTextReplacement;
      if (!handler) return;
      const longest = 40;
      // The word as typed since the last space, a click, an arrow or a
      // composed letter; the box it is typed in; and what the app said. A
      // word begun against letters already there is refused in select().
      let word = '', box = null, answer = null;
      const forget = () => { word = ''; answer = null; };

      // Code and terminals, where a replaced word is a bug, and boxes that
      // hold a password or a code.
      const code = '.monaco-editor, .CodeMirror, .cm-editor, .ace_editor, .xterm, .terminal, [role="code"], [role="terminal"], [role="application"] textarea, pre, code';
      const secret = /password|one-time-code|username|email|url|tel|cc-/i;
      const mono = /mono|courier|consolas|menlo|\bcode\b/i;
      const wants = el => {
        if (!(el instanceof HTMLElement) || el.spellcheck !== false) return false;
        const area = el instanceof HTMLTextAreaElement;
        if (area ? el.disabled || el.readOnly : !el.isContentEditable) return false;
        if (secret.test(el.getAttribute('autocomplete') || '')) return false;
        if (/^(email|url|tel|numeric|decimal|none)$/i.test(el.inputMode || '')) return false;
        if (el.closest(code)) return false;
        const style = getComputedStyle(el);
        return !mono.test(style.fontFamily) && !(style.webkitTextSecurity && style.webkitTextSecurity !== 'none');
      };

      // Whether what comes just before the word on its line is a space or
      // nothing: a word split over a bold letter isn't a word by itself.
      const opens = (node, start, host) => {
        if (start > 0) return /\s/.test(node.data[start - 1]);
        for (let at = node; at && at !== host; at = at.parentNode) {
          if (at !== node && !getComputedStyle(at).display.startsWith('inline')) return true;
          const before = at.previousSibling;
          if (!before) continue;
          if (before.nodeName === 'BR') return true;
          if (before.nodeType === 1 && !getComputedStyle(before).display.startsWith('inline')) return true;
          return before.nodeType !== 8 && /\s$/.test(before.textContent);
        }
        return true;
      };

      // The word, selected where it stands right before the caret; and how
      // to put the caret back after it. Null when the box says otherwise.
      const select = el => {
        if (el instanceof HTMLTextAreaElement) {
          const end = el.selectionStart, start = end - word.length;
          if (end !== el.selectionEnd || start < 0 || el.value.slice(start, end) !== word) return null;
          if (start > 0 && !/\s/.test(el.value[start - 1])) return null;
          el.setSelectionRange(start, end);
          return () => { if (el.selectionStart === start && el.selectionEnd === end) el.setSelectionRange(end, end); };
        }
        const selection = document.getSelection();
        if (!selection || !selection.isCollapsed) return null;
        const node = selection.anchorNode, end = selection.anchorOffset, start = end - word.length;
        if (!node || node.nodeType !== 3 || !el.contains(node) || start < 0) return null;
        if (node.data.slice(start, end) !== word || !opens(node, start, el)) return null;
        selection.setBaseAndExtent(node, start, node, end);
        return () => {
          if (selection.isCollapsed || selection.anchorNode !== node || !node.isConnected) return;
          selection.collapse(node, Math.min(end, node.length));
        };
      };

      const replace = el => {
        const back = select(el);
        if (!back) return;
        // Editors that keep their own selection (Lexical, Draft) read it on
        // this event, which WebKit would only send after the edit.
        if (!(el instanceof HTMLTextAreaElement)) document.dispatchEvent(new Event('selectionchange'));
        document.execCommand('insertText', false, answer);
        // An editor that refused the edit, or makes it a moment later, is
        // left with the caret after the word, never with the word selected
        // under the key now on its way.
        back();
      };

      window.addEventListener('keydown', event => {
        if (!event.isTrusted) return;
        const el = event.composedPath()[0];
        if (el?.spellcheck !== false) { if (box) { box = null; forget(); } return; }
        if (event.isComposing || event.keyCode === 229 || event.metaKey || event.ctrlKey) return forget();
        const key = event.key;
        if (el !== box) { box = el; forget(); }
        if (key === ' ' || key === 'Enter') {
          // Return in an open list of people or tags picks from it.
          const picking = key === 'Enter' && (el.getAttribute('aria-expanded') === 'true' || el.getAttribute('aria-activedescendant'));
          if (word && answer && !event.defaultPrevented && !picking && wants(el)) replace(el);
          return forget();
        }
        if (key === 'Shift' || key === 'CapsLock' || key === 'Alt') return;
        answer = null;
        if (key === 'Backspace' && !event.altKey && word) { word = word.slice(0, -1); }
        else if ([...key].length !== 1) return forget();
        else word += key;
        if (!word) return;
        if (word.length > longest || !wants(el)) return forget();
        const asked = word;
        handler.postMessage(asked).then(phrase => {
          if (typeof phrase === 'string' && word === asked && box === el) answer = phrase;
        }, () => {});
      }, true);
      for (const kind of ['mousedown', 'compositionstart', 'paste', 'drop', 'blur'])
        window.addEventListener(kind, event => { if (box && event.isTrusted) forget(); }, true);
    })();
    """#
}
