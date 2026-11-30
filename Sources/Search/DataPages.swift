import Foundation

/// A feed, a sitemap or any other XML file opened on its own was a blob of
/// run-together text: WebKit drew the document's words and nothing else.
/// Safari and Chrome draw it as a tree instead, with the same line about it
/// having no style of its own, and so does Search now: tags, attributes and
/// text, each element with children folded open or shut by its triangle.
/// Only a document that is XML and nothing else: XHTML, SVG and MathML are
/// pages and pictures, and a file that names a stylesheet for itself
/// (`<?xml-stylesheet?>`, as a styled feed does) is drawn the way it asked.
///
/// JSON opened on its own, which WebKit shows as one long line in a `<pre>`,
/// still opens as that text, as sent, but with a "Pretty-print" box at the
/// top, as in Chrome: ticked, it is set out the same way as XML, indented,
/// coloured, each object and array folding, and its web addresses links.
/// Text that doesn't parse, or is too large to be worth parsing, is left as
/// WebKit drew it.
///
/// No setting, as in the browsers it follows. Run in Search's world at the
/// end of the main frame's document: by then the whole file has been read.
/// Nothing from the file reaches the page as markup: every name and value is
/// set as text, and only web addresses become links.
enum DataPages {
    static let script = #"""
    (() => {
      try {
        const d = document;
        const type = (d.contentType || "").toLowerCase();
        const XHTML = "http://www.w3.org/1999/xhtml";
        const el = (tag, cls, text) => {
          const e = d.createElementNS(XHTML, tag);
          if (cls) e.className = cls;
          if (text != null) e.textContent = text;
          return e;
        };
        const style = (css) => {
          const sheet = new CSSStyleSheet();
          sheet.replaceSync(css);
          d.adoptedStyleSheets = [...d.adoptedStyleSheets, sheet];
        };
        const web = (s) => /^https?:\/\/[^\s]+$/i.test(s);
        // The triangle, and what folding hides: shared by both views.
        const common = `
          :root { color-scheme: light dark; }
          html, body { margin: 0; background: Canvas; color: CanvasText; }
          .dp { font: 13px/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; padding: 8px 16px 24px; }
          .dp .kids { margin-left: 1.4em; }
          .dp .line { white-space: pre-wrap; overflow-wrap: anywhere; }
          .dp .fold { cursor: default; display: inline-block; width: 1.1em; margin-left: -1.1em;
                      color: #888; user-select: none; text-align: center; }
          .dp .fold::before { content: "\\25BC"; font-size: 0.7em; }
          .dp .shut > .line > .fold::before { content: "\\25B6"; }
          .dp .shut > .kids, .dp .shut > .end { display: none; }
          .dp .more { display: none; color: #888; }
          .dp .shut > .line .more { display: inline; }
          .dp a { color: inherit; }
          .dp .truncated { margin-top: 8px; color: #888; font-style: italic; }
        `;
        const fold = (box) => {
          const f = el("span", "fold");
          f.addEventListener("click", (e) => {
            // ⌥-click folds or opens everything inside, as in Safari's.
            const shut = !box.classList.contains("shut");
            box.classList.toggle("shut", shut);
            if (e.altKey) box.querySelectorAll(".box").forEach((b) => b.classList.toggle("shut", shut));
          });
          return f;
        };

        // A tree this large would hang the page: drawing stops there, and
        // says so at the end, as Safari's does.
        const LIMIT = 200000;
        const truncated = () => el("div", "line truncated",
          "Truncated: only the first " + LIMIT.toLocaleString("en-US") + " nodes are shown.");

        const root = d.documentElement;
        const xml = root && root.namespaceURI !== XHTML
          && root.namespaceURI !== "http://www.w3.org/2000/svg"
          && root.namespaceURI !== "http://www.w3.org/1998/Math/MathML"
          && /(^|[\/+])xml$/.test(type);
        if (xml) {
          for (const n of d.childNodes) {
            if (n.nodeType === Node.PROCESSING_INSTRUCTION_NODE && n.target === "xml-stylesheet") return;
          }
          let count = 0;
          const open = (line, e, closed) => {
            line.append(el("span", "punct", "<"), el("span", "tag", e.nodeName));
            for (const a of e.attributes) {
              line.append(" ", el("span", "attr", a.name), el("span", "punct", "=\""),
                          el("span", "value", a.value), el("span", "punct", "\""));
            }
            line.append(el("span", "punct", closed ? "/>" : ">"));
          };
          const close = (line, e) => line.append(el("span", "punct", "</"), el("span", "tag", e.nodeName), el("span", "punct", ">"));
          const draw = (n) => {
            if (++count > LIMIT) return null;
            switch (n.nodeType) {
              case Node.ELEMENT_NODE: {
                const kids = [...n.childNodes].filter((c) => !(c.nodeType === Node.TEXT_NODE && !c.data.trim()));
                const box = el("div", "box");
                const line = el("div", "line");
                box.append(line);
                if (!kids.length) { open(line, n, true); return box; }
                if (kids.length === 1 && kids[0].nodeType === Node.TEXT_NODE && !kids[0].data.trim().includes("\n")) {
                  open(line, n, false);
                  line.append(el("span", "text", kids[0].data.trim()));
                  close(line, n);
                  return box;
                }
                line.append(fold(box));
                open(line, n, false);
                const more = el("span", "more", "…");
                line.append(more);
                const shutEnd = el("span", "more");
                close(shutEnd, n);
                line.append(shutEnd);
                const inside = el("div", "kids");
                for (const c of kids) { const k = draw(c); if (k) inside.append(k); }
                const end = el("div", "line end");
                close(end, n);
                box.append(inside, end);
                return box;
              }
              case Node.TEXT_NODE:
                return el("div", "line text", n.data.trim());
              case Node.CDATA_SECTION_NODE:
                return el("div", "line cdata", "<![CDATA[ " + n.data.trim() + " ]]>");
              case Node.COMMENT_NODE:
                return el("div", "line comment", "<!-- " + n.data.trim() + " -->");
              case Node.PROCESSING_INSTRUCTION_NODE:
                return el("div", "line pi", "<?" + n.target + " " + n.data + "?>");
              default:
                return null;
            }
          };
          const tree = el("div", "dp");
          for (const n of d.childNodes) {
            if (n.nodeType === Node.DOCUMENT_TYPE_NODE) continue;
            const k = draw(n);
            if (k) tree.append(k);
          }
          if (count > LIMIT) tree.append(truncated());
          const html = el("html");
          const body = el("body");
          const note = el("div", "note", "This XML file does not appear to have any style information associated with it. The document tree is shown below.");
          body.append(note, tree);
          html.append(el("head"), body);
          d.replaceChild(html, root);
          style(common + `
            .note { font: 13px -apple-system, system-ui, sans-serif; padding: 10px 16px;
                    border-bottom: 1px solid color-mix(in srgb, CanvasText 20%, transparent); }
            .tag { color: #881280; } .attr { color: #994500; } .value { color: #1a1aa6; }
            .comment { color: #236e25; } .pi, .punct { color: #881280; } .cdata { color: #555; }
            @media (prefers-color-scheme: dark) {
              .tag, .pi, .punct { color: #5db0d7; } .attr { color: #9bbbdc; } .value { color: #f29766; }
              .comment { color: #6a9955; } .cdata { color: #aaa; }
            }
          `);
          return;
        }

        if (!/^(application\/([\w.+-]+\+)?json|text\/json)$/.test(type)) return;
        const pre = d.body && d.body.children.length === 1 && d.body.firstElementChild;
        if (!pre || pre.localName !== "pre") return;
        const text = pre.textContent;
        if (!text || text.length > 20 * 1024 * 1024) return;
        // On load only a plain parse, to know the box is worth showing; the
        // tree is drawn the first time the box is ticked.
        let value;
        try { value = JSON.parse(text); } catch (_) { return; }
        if (value === null || typeof value !== "object") return;
        // A number too long for a double keeps the digits it was sent with,
        // where WebKit can say what they were. Only when the text has such a
        // number, so a plain file isn't parsed through a function per value.
        const NUM = Symbol();
        const exact = () => {
          if (!/\d{16}/.test(text)) return value;
          try {
            return JSON.parse(text, function (k, v, context) {
              if (typeof v === "number" && context && typeof context.source === "string" && String(v) !== context.source) {
                return { [NUM]: context.source };
              }
              return v;
            });
          } catch (_) { return value; }
        };
        let count = 0;

        const draw = (v, key, last) => {
          if (++count > LIMIT) return null;
          const box = el("div", "box");
          const line = el("div", "line");
          box.append(line);
          if (key != null) line.append(el("span", "key", JSON.stringify(key)), el("span", "punct", ": "));
          const comma = last ? "" : ",";
          if (v !== null && typeof v === "object" && !(NUM in v)) {
            const list = Array.isArray(v);
            const entries = list ? v.map((x, i) => [null, x]) : Object.entries(v);
            const [a, b] = list ? ["[", "]"] : ["{", "}"];
            if (!entries.length) { line.append(el("span", "punct", a + b + comma)); return box; }
            line.prepend(fold(box));
            line.append(el("span", "punct", a));
            const n = entries.length;
            line.append(el("span", "more", "…" + b + comma + "  // " + n + (list ? (n === 1 ? " item" : " items") : (n === 1 ? " key" : " keys"))));
            const inside = el("div", "kids");
            for (let i = 0; i < n && count <= LIMIT; i++) {
              const k = draw(entries[i][1], entries[i][0], i === n - 1);
              if (k) inside.append(k);
            }
            box.append(inside, el("div", "line end punct", b + comma));
            return box;
          }
          if (typeof v === "string") {
            const s = el("span", "string");
            if (web(v)) {
              const link = el("a", null, v);
              link.href = v;
              s.append("\"", link, "\"");
            } else {
              s.textContent = JSON.stringify(v);
            }
            line.append(s);
          } else if (v !== null && typeof v === "object") {
            line.append(el("span", "number", v[NUM]));
          } else {
            line.append(el("span", v === null ? "null" : typeof v, String(v)));
          }
          if (comma) line.append(el("span", "punct", comma));
          return box;
        };

        let tree = null;
        const bar = el("label", "bar");
        const box = el("input");
        box.type = "checkbox";
        box.checked = false;
        bar.append(box, " Pretty-print");
        const show = () => {
          if (box.checked && !tree) {
            tree = el("div", "dp");
            const top = draw(exact(), null, true);
            if (top) tree.append(top);
            if (count > LIMIT) tree.append(truncated());
            value = null;
            d.body.append(tree);
          }
          if (tree) tree.hidden = !box.checked;
          pre.hidden = box.checked;
        };
        box.addEventListener("change", show);
        d.body.prepend(bar);
        show();
        style(common + `
          .bar { display: block; font: 13px -apple-system, system-ui, sans-serif; padding: 8px 16px;
                 border-bottom: 1px solid color-mix(in srgb, CanvasText 20%, transparent); user-select: none; }
          pre { margin: 8px 16px; white-space: pre-wrap; overflow-wrap: anywhere; }
          .key { color: #881280; } .string { color: #1a1aa6; } .number { color: #1c00cf; }
          .boolean, .null { color: #994500; } .punct, .more { color: #888; }
          @media (prefers-color-scheme: dark) {
            .key { color: #9bbbdc; } .string { color: #f29766; } .number { color: #b5cea8; }
            .boolean, .null { color: #5db0d7; }
          }
        `);
      } catch (_) {}
    })();
    """#
}
