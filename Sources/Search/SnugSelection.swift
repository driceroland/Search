import WebKit

// Selected words highlighted as words, without the bars beside them (#2849).
//
// WebKit fills the room beside and between the blocks a selection runs over,
// up to the edge of what holds them: select a paragraph and a few lines of a
// list, and each line is a bar across the page, with a thin one beside the
// line the selection stops in. Safari does the same, Chrome doesn't. None of
// WebKit's feature flags turns it off, so the page's own selection is drawn
// clear, and the same words are painted with a CSS highlight, which covers
// words and pictures and nothing else.
//
// Off unless turned on in Settings › Browsing › Pages. Off, not a line of it
// reaches a page.

@MainActor
enum SnugSelection {
    static let key = "pages.snugSelection"
    /// Whether pages get the script. Set from Settings.
    static var on = false

    /// For a page already up when it is turned off: WebKit paints again.
    static let off = "if (globalThis.__searchSnug) globalThis.__searchSnug(false);"

    /// Whatever this can't paint as well as WebKit is left to WebKit, bars
    /// and all, so that words selected are never left looking unselected:
    /// a selection in a field, in editable text (where a selected empty line
    /// would show nothing) or inside a shadow root, one that meets a site's
    /// own ::selection colour, and one too long to read through as it grows.
    nonisolated static let script = """
    (() => {
      // Turned back on over a page that already has it.
      if (globalThis.__searchSnug) { globalThis.__searchSnug(true); return; }
      if (!globalThis.CSS || !CSS.highlights || typeof Highlight !== 'function') return;
      const MOST = 20000;
      const names = ['search-selection', 'search-selection-quiet'];
      let on = true, sheet = null, marks = null, clear = false;
      // What each element said, for as long as one selection lasts.
      let read = new Map();

      // One sheet, put in the page at its first selection and left there:
      // taking it out and back costs the page a look at every element. In a
      // layer, so a site's own ::selection wins over it. The greys are what
      // WebKit paints in a window that isn't in front, as it blends them.
      // Below Find's highlights, and on screen only: WebKit prints no
      // selection.
      function make() {
        sheet = new CSSStyleSheet();
        // For Dark pages, which darkens a page's sheets (DuskColours.swift).
        // Marked in Search's world, where the page can't see it.
        sheet.__searchOwn = true;
        sheet.replaceSync(`@media screen {
          @layer search-selection { ::selection { background-color: transparent; } }
          ::highlight(${names[0]}) { background-color: Highlight; }
          ::highlight(${names[1]}) { background-color: rgba(197, 197, 197, .6); }
          ::highlight(${names[1]}) { background-color: light-dark(rgba(197, 197, 197, .6), rgba(70, 70, 70, .8)); }
        }`);
        marks = names.map(() => { const mark = new Highlight(); mark.priority = -1; return mark; });
      }

      function native() {
        if (!sheet) return;
        for (const mark of marks) mark.clear();
        if (clear) { sheet.disabled = true; clear = false; }
      }

      function paint(ranges) {
        if (!sheet) make();
        // A page may set its own sheets, or these names, again at any time.
        if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
        names.forEach((name, i) => { if (CSS.highlights.get(name) !== marks[i]) CSS.highlights.set(name, marks[i]); });
        for (const mark of marks) mark.clear();
        const mark = marks[document.hasFocus() ? 0 : 1];
        for (const range of ranges) mark.add(range);
        if (!clear) { sheet.disabled = false; clear = true; }
      }

      function look(element) {
        let said = read.get(element);
        if (!said) {
          const own = getComputedStyle(element, '::selection').backgroundColor;
          said = {
            none: getComputedStyle(element).webkitUserSelect === 'none',
            own: own !== '' && own !== 'transparent' && own !== 'rgba(0, 0, 0, 0)'
          };
          read.set(element, said);
        }
        return said;
      }

      function after(node) {
        while (node && !node.nextSibling) node = node.parentNode;
        return node && node.nextSibling;
      }

      // The range without what the page says can't be selected, which isn't
      // copied and which WebKit leaves unpainted. Null to leave it to WebKit.
      function pieces(range) {
        const from = range.startContainer, to = range.endContainer;
        const first = from.nodeType === 1 ? from.childNodes[range.startOffset] || after(from) : from;
        const stop = to.nodeType === 1 ? to.childNodes[range.endOffset] || after(to) : after(to);
        const walk = document.createTreeWalker(document, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
        const list = [];
        let run = null, last = null, cut = false, seen = 0;
        const close = () => {
          if (!run) return;
          run.setEndAfter(last);
          list.push(run);
          run = null;
        };
        if (!first) return null;
        walk.currentNode = first;
        for (let node = first; node && node !== stop; node = walk.nextNode()) {
          if (++seen > MOST) return null;
          const text = node.nodeType === 3;
          // What is painted: words, and whatever has nothing in it to read,
          // a picture or a part of the page with a tree of its own.
          if (!text && node.firstChild && !node.shadowRoot) continue;
          const element = text ? node.parentElement : node;
          if (!element) continue;
          const { none, own } = look(element);
          if (own) return null;
          if (none) { close(); cut = true; continue; }
          if (!run) {
            run = document.createRange();
            if (node === from) run.setStart(from, range.startOffset); else run.setStartBefore(node);
          }
          last = node;
        }
        if (!cut) return [range.cloneRange()];
        if (run) { run.setEnd(to, range.endOffset); list.push(run); }
        return list;
      }

      function follow() {
        if (!on) return;
        const selection = getSelection();
        // Nothing selected paints nothing: the sheet can stay as it is.
        if (!selection || selection.type !== 'Range') {
          read = new Map();
          if (marks) for (const mark of marks) mark.clear();
          return;
        }
        // In a field or a shadow root, WebKit gives the page an empty range
        // where it stands; from one tree into another, none at all.
        if (selection.isCollapsed || !selection.rangeCount) return native();
        const range = selection.getRangeAt(0), held = range.commonAncestorContainer;
        const element = held.nodeType === 1 ? held : held.parentElement;
        if (element && element.isContentEditable) return native();
        const list = pieces(range);
        if (list) paint(list); else native();
      }

      // On the window and first, so a page can't keep the change to itself.
      addEventListener('selectionchange', follow, true);
      // WebKit can give a field the selection as it takes the keys and not say
      // so (the first time, in a view in no window): looked at again once it has.
      addEventListener('focusin', () => { if (clear) setTimeout(follow); }, true);
      // The other grey as the window goes behind, and the colour as it is back.
      addEventListener('focus', event => { if (event.target === globalThis) follow(); });
      addEventListener('blur', event => { if (event.target === globalThis) follow(); });
      Object.defineProperty(globalThis, '__searchSnug', { value: want => {
        on = want;
        if (on) follow(); else native();
      } });
      follow();
    })();
    """
}
