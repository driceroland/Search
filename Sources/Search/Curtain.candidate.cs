// Generated from Sources/Search/Curtain.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Veil(string selector, string label, string? note, DateTimeOffset date, string? print, string? family, Shape? shape)
{
    public string id
    {
        get
        {
            return selector;
        }
    }

    public record struct Shape(double? width = null, double? height = null, double? dx = null, double? dy = null)
    {
        public Shape over(Shape? old)
        {
            return new Shape(width: (width ?? old?.width), height: (height ?? old?.height), dx: (dx ?? old?.dx), dy: (dy ?? old?.dy));
        }

        public bool moved
        {
            get
            {
                return ((dx != null) || (dy != null));
            }
        }

        public bool resized
        {
            get
            {
                return ((width != null) || (height != null));
            }
        }

        public string done
        {
            get
            {
                return (((moved && resized) ? "Moved and resized" : moved) ? "Moved" : "Resized");
            }
        }
    }

    public string target
    {
        get
        {
            return ((print == null) ? selector : $"[data-office-veiled~=\"{(key)}\"]");
        }
    }
}

internal sealed class Curtain : ObservableObject
{
    public Dictionary<string, List<Veil>> byHost = new Dictionary<string, List<Veil>> {  };

    private bool saving = false;

    public Curtain()
    {
        load();
    }

    public void restoreAll(string on)
    {
        byHost[on] = null;
        save();
    }

    private static Uri @file
    {
        get
        {
            return Store.@file("hidden.json");
        }
    }
}

internal sealed class VeilRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeVeil";
}

internal static class Veiling
{
    public static readonly string sheets = "if (!window.__officeSheet) window.__officeSheet = function (id, css) {\n  var all = window.__officeSheets || (window.__officeSheets = {});\n  try {\n    var made = all[id] || (all[id] = new CSSStyleSheet());\n    made.replaceSync(css);\n    var adopted = document.adoptedStyleSheets;\n    if (adopted.indexOf(made) < 0) document.adoptedStyleSheets = adopted.concat([made]);\n    return;\n  } catch (e) {}\n  var s = document.getElementById(id);\n  if (!s) {\n    s = document.createElement('style');\n    s.id = id;\n    (document.head || document.documentElement).appendChild(s);\n  }\n  s.textContent = css;\n};";

    public static readonly string marks = "if (!window.__officePrint) (function () {\n  // Its kind, the picture it carries, and what it says, from the\n  // document rather than the screen, so a hidden thing reads the same.\n  window.__officePrint = function (el) {\n    var media = /^(IMG|VIDEO|IFRAME)$/.test(el.tagName) ? el : el.querySelector('img,video,iframe');\n    var src = media ? (media.getAttribute('src') || '').split('?')[0].slice(0, 200) : '';\n    var text = (el.textContent || '').replace(/\\s+/g, ' ').trim().slice(0, 160);\n    return el.tagName.toLowerCase() + '\\n' + src + '\\n' + text;\n  };\n  var parts = function (print) {\n    var at = print.indexOf('\\n'), next = print.indexOf('\\n', at + 1);\n    return { tag: print.slice(0, at), src: print.slice(at + 1, next), text: print.slice(next + 1) };\n  };\n  var words = function (text) {\n    var set = {};\n    text.toLowerCase().split(' ').forEach(function (w) { if (w) set[w] = true; });\n    return Object.keys(set);\n  };\n  // The same thing at the same place: of the same kind, and three\n  // quarters of its words in common (a price or a date may move), or,\n  // with no words at all, the same picture.\n  var alike = function (el, print) {\n    var was = parts(print), now = parts(window.__officePrint(el));\n    if (was.tag !== now.tag) return false;\n    if (!was.text || !now.text) return !was.text && !now.text && was.src === now.src;\n    var a = words(was.text), b = words(now.text), shared = 0;\n    a.forEach(function (w) { if (b.indexOf(w) >= 0) shared++; });\n    return shared / (a.length + b.length - shared) >= 0.75;\n  };\n  var guards = [], seen = null;\n  var mark = function (el, key, on) {\n    var list = (el.getAttribute('data-office-veiled') || '').split(' ').filter(function (k) { return k && k !== key; });\n    if (on) list.push(key);\n    if (list.length) el.setAttribute('data-office-veiled', list.join(' '));\n    else el.removeAttribute('data-office-veiled');\n  };\n  var pass = function () {\n    guards.forEach(function (g) {\n      var found = [];\n      try {\n        found = Array.prototype.filter.call(document.querySelectorAll(g.s), function (el) { return alike(el, g.p); });\n      } catch (e) {}\n      // Not at its place: word for word, and the only one, among its kind.\n      var said = parts(g.p).text;\n      if (!found.length && g.f && said.length >= 4) {\n        try {\n          var kin = document.querySelectorAll(g.f);\n          for (var i = 0; i < kin.length && i < 1000; i++) {\n            if (window.__officePrint(kin[i]) === g.p) found.push(kin[i]);\n          }\n        } catch (e) {}\n      }\n      if (found.length !== 1) found = [];\n      document.querySelectorAll('[data-office-veiled~=\"' + g.k + '\"]').forEach(function (el) {\n        if (found.indexOf(el) < 0) mark(el, g.k, false);\n      });\n      found.forEach(function (el) { mark(el, g.k, true); });\n    });\n  };\n  // The things to check, read from the comments in the site's sheet.\n  window.__officeGuard = function (css) {\n    guards = [];\n    var re = /\\/\\*office-guard (.*?)\\*\\//g, m;\n    while ((m = re.exec(css))) {\n      try { guards.push(JSON.parse(m[1])); } catch (e) {}\n    }\n    if (guards.length && !seen) {\n      seen = new MutationObserver(function () { if (guards.length) pass(); });\n      seen.observe(document, { childList: true, subtree: true, characterData: true,\n                               attributes: true, attributeFilter: ['src', 'class', 'id'] });\n    }\n    pass();\n  };\n})();";

    public static readonly string pattern = "function steady(c) {\n  return /^[a-zA-Z][\\w-]{2,29}$/.test(c) && !/\\d{3,}/.test(c) &&\n         !/^(css|sc|jsx|emotion|svelte|styles?)-/.test(c);\n}\nfunction pattern(el) {\n  var classes = (typeof el.className === 'string' ? el.className.trim().split(/\\s+/) : [])\n    .filter(steady).slice(0, 6);\n  return classes.length ? el.tagName.toLowerCase() + '.' + classes.map(CSS.escape).join('.') : '';\n}";
}
