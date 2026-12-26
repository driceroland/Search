// Generated from Sources/Search/Translate.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct TranslationMark(string? from, string to, Phase phase)
{
}

internal sealed class PageTranslator
{
    public static readonly string alwaysKey = "translate.always";

    public static bool enabled
    {
        get
        {
            return available;
        }
    }

    public static bool fake
    {
        get
        {
            return (Store.testing && (ProcessInfo.processInfo.environment["SEARCH_TRANSLATE_FAKE"] != null));
        }
    }

    public static Locale.Language preferredTarget
    {
        get
        {
            var choice = Shared.prefs.translateTarget;
            return (choice.isEmpty ? reader : new Locale.Language(identifier: choice));
        }
    }

    public readonly Locale.Language target;

    public Locale.Language? source;

    private Task<void, Never>? task;

    private List<WKFrameInfo> frames = new List<WKFrameInfo> {  };

    private Dictionary<string, Translate?> sessions = new Dictionary<string, Translate?> {  };

    private List<AnyObject> leases = new List<AnyObject> {  };

    private Dictionary<string, string> cache = new Dictionary<string, string> {  };

    public Dictionary<string, Any> report = new Dictionary<string, Any> {  };

    private Action? done;

    private PageTranslator(Tab tab, Locale.Language target)
    {
        this.tab = tab;
        this.web = tab.built;
        this.target = target;
    }

    public void changed(WKFrameInfo? @in)
    {
        jobs?.yield(@in);
    }

    public void arrived(WKFrameInfo frame)
    {
        jobs?.yield(frame);
    }

    private void finish()
    {
        if ((done is { } __swiftOptional1))
        {
            this.done = null;
            __swiftOptional1(report);
        }
    }

    public record struct Unit(long id, List<string> parts, List<bool> gaps, List<bool> @fixed)
    {
        public long id { get; init; } = id;
        public List<string> parts { get; init; } = parts;
        public List<bool> gaps { get; init; } = gaps;
        public List<bool> @fixed { get; init; } = @fixed;
    }

    public struct Failure : LocalizedError
    {
        public readonly string message;

        public Failure(string message)
        {
            this.message = message;
        }

        public string? errorDescription
        {
            get
            {
                return message;
            }
        }
    }

    public static readonly string restoreCall = "return window.__searchTr ? __searchTr.restore() : 0";

    public static readonly string script = "if (!window.__searchTr) (function () {\n  // Left as they are, with everything in them.\n  var SKIP = { script:1, style:1, noscript:1, textarea:1, input:1, select:1, option:1, code:1, pre:1,\n               kbd:1, samp:1, 'var':1, svg:1, math:1, canvas:1, template:1, iframe:1, frame:1,\n               object:1, embed:1, video:1, audio:1, head:1 };\n  // Inline: a sentence goes on through them.\n  var INLINE = { a:1, abbr:1, b:1, bdi:1, bdo:1, big:1, cite:1, data:1, del:1, dfn:1, em:1, font:1,\n                 i:1, ins:1, label:1, mark:1, nobr:1, q:1, s:1, small:1, span:1, strike:1, strong:1,\n                 sub:1, sup:1, time:1, tt:1, u:1, img:1, wbr:1, code:1, kbd:1, samp:1, 'var':1 };\n  // Read as part of the sentence around them, never written.\n  var FIXED = { code:1, kbd:1, samp:1, 'var':1 };\n  var ATTRS = ['title', 'alt', 'placeholder', 'aria-label'];\n  var LETTER = /\\p{L}/u, SPACE = /\\S/;\n  var texts = new Map();      // text node -> { orig, ours, sent, kept }\n  var attrs = new Map();      // element -> { name: the same }\n  var units = [];             // id -> { targets }\n  var watched = [], touched = [], whole = true;\n  var applying = false, timer = 0;\n  var run = null, out = null;\n\n  function post(m) { try { webkit.messageHandlers.officeTranslate.postMessage(m); } catch (e) {} }\n  function pending(rec, v) { return rec.ours !== v && rec.sent !== v && rec.kept !== v; }\n  function closed(el) {\n    if (el.getAttribute('translate') === 'no') return true;\n    if (el.classList && el.classList.contains('notranslate')) return true;\n    var c = el.getAttribute('contenteditable');\n    return c !== null && c !== 'false';\n  }\n  function blockOf(n) {\n    var el = n.parentNode;\n    while (el && el.nodeType === 1 && INLINE[el.localName]) el = el.parentNode;\n    return el;\n  }\n  function close() {\n    if (run && run.targets.some(function (t) { return !t.fixed; })) {\n      var id = units.length;\n      units.push({ targets: run.targets });\n      out.push({ id: id, parts: run.parts, gaps: run.gaps, fixed: run.targets.map(function (t) { return !!t.fixed; }), at: run.at });\n    }\n    run = null;\n  }\n  function part(text, target, at, block, lead) {\n    if (run && (run.block !== block || run.parts.length >= 16 || run.chars + text.length > 1500)) close();\n    if (!run) run = { block: block, parts: [], gaps: [], targets: [], chars: 0, space: false, at: at };\n    run.gaps.push(run.parts.length > 0 && (run.space || lead));\n    run.parts.push(text.trim());\n    run.targets.push(target);\n    run.chars += text.length;\n    run.space = /\\s$/.test(text);\n  }\n  function fixedPart(el) {\n    var t = el.textContent;\n    if (!SPACE.test(t)) { if (run) run.space = true; return; }\n    part(t, { fixed: true }, el, blockOf(el), /^\\s/.test(t));\n  }\n  function attributes(el) {\n    var name = el.localName;\n    for (var i = 0; i < ATTRS.length; i++) {\n      var a = ATTRS[i];\n      if (a === 'alt' && name !== 'img' && name !== 'area' && name !== 'input') continue;\n      if (a === 'placeholder' && name !== 'input' && name !== 'textarea') continue;\n      var v = el.getAttribute(a);\n      if (!v || !LETTER.test(v)) continue;\n      var map = attrs.get(el);\n      if (!map) { map = {}; attrs.set(el, map); }\n      var rec = map[a];\n      if (rec && !pending(rec, v)) continue;\n      if (!rec) { rec = map[a] = { orig: v }; } else if (rec.ours !== v) { rec.orig = v; rec.ours = null; }\n      rec.kept = null; rec.sent = v;\n      var id = units.length;\n      units.push({ targets: [{ el: el, attr: a, rec: rec }] });\n      out.push({ id: id, parts: [v.trim()], gaps: [false], fixed: [false], at: el });\n    }\n  }\n  // An element as the walk meets it: what it says about the sentence\n  // being read, and whether to go into it.\n  function element(el) {\n    var name = el.localName;\n    if (name === 'br') { close(); return NodeFilter.FILTER_SKIP; }\n    if (closed(el)) {\n      if (INLINE[name]) fixedPart(el); else close();\n      return NodeFilter.FILTER_REJECT;\n    }\n    if (el.hasAttribute('title') || el.hasAttribute('alt') || el.hasAttribute('placeholder') || el.hasAttribute('aria-label')) attributes(el);\n    if (SKIP[name]) {\n      if (FIXED[name]) fixedPart(el); else close();\n      return NodeFilter.FILTER_REJECT;\n    }\n    if (el.shadowRoot) { close(); watch(el.shadowRoot); walk(el.shadowRoot); close(); }\n    if (!INLINE[name]) close();\n    return NodeFilter.FILTER_SKIP;\n  }\n  function text(n) {\n    var v = n.nodeValue;\n    if (!v || !SPACE.test(v)) { if (run) run.space = true; return; }\n    var block = blockOf(n);\n    if (!LETTER.test(v)) { part(v, { fixed: true }, n.parentNode, block, /^\\s/.test(v)); return; }\n    var rec = texts.get(n);\n    if (rec && !pending(rec, v)) { close(); return; }\n    if (!rec) { rec = { orig: v }; texts.set(n, rec); }\n    else if (rec.ours !== v) { rec.orig = v; rec.ours = null; }\n    rec.kept = null; rec.sent = v;\n    part(v, { node: n, rec: rec }, n.parentNode, block, /^\\s/.test(v));\n  }\n  function walk(root) {\n    var doc = root.ownerDocument || root;\n    var w = doc.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {\n      acceptNode: function (n) { return n.nodeType === 1 ? element(n) : NodeFilter.FILTER_ACCEPT; }\n    });\n    for (var n = w.nextNode(); n; n = w.nextNode()) if (n.nodeType === 3) text(n);\n    close();\n  }\n  // Whether something changed is somewhere the walk goes.\n  function open(el) {\n    for (var e = el; e; ) {\n      if (e.nodeType === 11) { e = e.host; continue; }\n      if (e.nodeType !== 1) { e = e.parentNode; continue; }\n      if (SKIP[e.localName] || closed(e)) return false;\n      e = e.parentNode;\n    }\n    return true;\n  }\n  function top(el) {\n    if (!el || !el.getBoundingClientRect) return 1e9;\n    var r = el.getBoundingClientRect();\n    if (r.width === 0 && r.height === 0) return 1e8;\n    return r.bottom < 0 ? 1e7 - r.bottom : r.top;\n  }\n  function changed(node) {\n    if (!whole) touched.push(node);\n    if (touched.length > 200) { whole = true; touched = []; }\n    if (!timer) timer = setTimeout(function () { timer = 0; post({ dirty: 1 }); }, 300);\n  }\n  var observer = new MutationObserver(function (records) {\n    if (applying) return;\n    for (var i = 0; i < records.length; i++) {\n      var r = records[i], t = r.target;\n      if (r.type === 'characterData') {\n        var k = texts.get(t);\n        if (k && (k.ours === t.nodeValue || k.sent === t.nodeValue)) continue;\n        changed(t.parentNode);\n      } else if (r.type === 'attributes') {\n        var m = attrs.get(t), rec = m && m[r.attributeName];\n        if (rec && (rec.ours === t.getAttribute(r.attributeName) || rec.sent === t.getAttribute(r.attributeName))) continue;\n        changed(t);\n      } else {\n        var real = false;\n        for (var j = 0; j < r.addedNodes.length; j++) {\n          var a = r.addedNodes[j];\n          if (a.nodeType === 1 || (a.nodeType === 3 && LETTER.test(a.nodeValue))) { real = true; break; }\n        }\n        if (real) changed(t);\n      }\n    }\n  });\n  function watch(root) {\n    if (watched.indexOf(root) >= 0) return;\n    watched.push(root);\n    observer.observe(root, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATTRS });\n  }\n  window.__searchTr = {\n    // Every unit not yet sent: [id, parts, gaps, fixed], on screen first.\n    collect: function () {\n      if (document.designMode === 'on') return [];\n      out = [];\n      watch(document);\n      var title = window === window.top && document.querySelector('title');\n      if (title && title.firstChild && title.firstChild.nodeType === 3 && LETTER.test(title.textContent)) {\n        text(title.firstChild); close();\n      }\n      var roots = whole ? [document.body || document.documentElement] : touched;\n      whole = false; touched = [];\n      var seen = [];\n      for (var i = 0; i < roots.length; i++) {\n        var root = roots[i];\n        if (!root || !root.isConnected || seen.some(function (s) { return s.contains(root); })) continue;\n        if (root.nodeType === 1 && root !== document.body && !open(root)) continue;\n        seen.push(root);\n        if (root.nodeType === 1 && root !== document.body && root !== document.documentElement) {\n          if (element(root) !== NodeFilter.FILTER_SKIP) { close(); continue; }\n        }\n        walk(root);\n      }\n      if (texts.size > 20000) texts.forEach(function (rec, node) { if (!node.isConnected) texts.delete(node); });\n      var list = out; out = null;\n      var tops = list.map(function (u) { return top(u.at && u.at.nodeType === 1 ? u.at : u.at && u.at.parentElement); });\n      var order = list.map(function (u, i) { return i; }).sort(function (a, b) { return tops[a] - tops[b] || a - b; });\n      return order.map(function (i) { var u = list[i]; return [u.id, u.parts, u.gaps, u.fixed]; });\n    },\n    // [id, parts or null]: each part back in its own node; null keeps\n    // the unit as it is (already in your language, or can't be done).\n    apply: function (pairs) {\n      applying = true;\n      var n = 0;\n      for (var i = 0; i < pairs.length; i++) {\n        var u = units[pairs[i][0]], parts = pairs[i][1];\n        if (!u) continue;\n        units[pairs[i][0]] = null;\n        for (var j = 0; j < u.targets.length; j++) {\n          var t = u.targets[j];\n          if (t.fixed) continue;\n          var cur = t.node ? t.node.nodeValue : t.el.getAttribute(t.attr);\n          if (cur !== t.rec.sent) continue;          // changed meanwhile: the next round has it\n          t.rec.sent = null;\n          var p = parts && parts[j];\n          if (p == null || !SPACE.test(p)) { t.rec.kept = cur; continue; }\n          var o = t.rec.orig, v = o.match(/^\\s*/)[0] + p.trim() + o.match(/\\s*$/)[0];\n          t.rec.ours = v;\n          if (t.node) t.node.nodeValue = v; else t.el.setAttribute(t.attr, v);\n          n++;\n        }\n      }\n      observer.takeRecords();\n      applying = false;\n      return n;\n    },\n    // Show Original: each value back exactly as it was, where the page\n    // hasn't put something else there since.\n    restore: function () {\n      observer.disconnect();\n      clearTimeout(timer);\n      var n = 0;\n      texts.forEach(function (rec, node) { if (rec.ours != null && node.nodeValue === rec.ours) { node.nodeValue = rec.orig; n++; } });\n      attrs.forEach(function (map, el) {\n        for (var a in map) { var rec = map[a]; if (rec.ours != null && el.getAttribute(a) === rec.ours) { el.setAttribute(a, rec.orig); n++; } }\n      });\n      delete window.__searchTr;\n      return n;\n    }\n  };\n})();";

    public static readonly string announce = "if (window !== window.top) try { webkit.messageHandlers.officeTranslate.postMessage({ frame: 1 }); } catch (e) {}";
}

private sealed class SessionLease : Closable
{
    public TranslationSession session;

    private NSView? host;

    private CheckedContinuation<void, Never>? hold;

    private bool closed = false;

    public void close()
    {
        closed = true;
        hold?.resume();
        hold = null;
        host?.removeFromSuperview();
        host = null;
    }
}

private record struct SessionHost(TranslationSession.Configuration configuration, Action<TranslationSession> work) : View
{
    public TranslationSession.Configuration configuration { get; init; } = configuration;
    public Action<TranslationSession> work { get; init; } = work;
}

internal sealed class TranslateRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeTranslate";
}

partial class Tab
{
    public void toggleTranslation()
    {
        if ((translator is { } __swiftOptional9) && (translation?.failed != true))
        {
            __swiftOptional9.end(restore: true);
        }
        else
        {
            PageTranslator.start(this);
        }
    }

    public bool alwaysTranslates(string code)
    {
        return (shy ? (translateLanguages.contains(code) || Shared.prefs.translateAlways.contains(code)) : Shared.prefs.translateAlways.contains(code));
    }

    public void setAlwaysTranslates(string code, bool on)
    {
        if (shy)
        {
            if (on)
            {
                translateLanguages.insert(code);
            }
            else
            {
                translateLanguages.remove(code);
            }
        }
        else
        {
            if (on)
            {
                Shared.prefs.translateAlways.insert(code);
            }
            else
            {
                Shared.prefs.translateAlways.remove(code);
            }
        }
    }
}

internal record struct TranslateSign(Color colour, bool shown = false) : View
{
    public Tab tab;

    private bool showing = false;

    private bool hovering = false;
}

internal record struct TranslateMenu(Action done) : View
{
    public Action done { get; init; } = done;
    public Tab tab;

    private record struct Item(string symbol, string title, Action act) : View
    {
        public string symbol { get; init; } = symbol;
        public string title { get; init; } = title;
        public Action act { get; init; } = act;
        private bool hovering = false;
    }
}

internal struct TranslateLanguageList : View
{
    public Preferences prefs;
}

internal struct TranslateTargetPicker : View
{
    public TranslateTargetPicker() { }

    public Preferences prefs;

    private List<string> languages = new List<string> {  };
}
