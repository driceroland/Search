// Generated from Sources/Search/GoToSelection.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class SelectionRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeSelection";

    public static readonly string watch = "(function () {\n  if (window.__officeSelection) return;\n  window.__officeSelection = true;\n  function read() {\n    var el = document.activeElement;\n    if (el && el.tagName === 'INPUT' && el.type === 'password') return '';\n    if (el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT')) {\n      try {\n        var from = el.selectionStart, to = el.selectionEnd;\n        if (typeof from === 'number' && typeof to === 'number' && to > from) return el.value.slice(from, to);\n      } catch (e) {}\n    }\n    var s = document.getSelection();\n    return s ? s.toString() : '';\n  }\n  document.addEventListener('contextmenu', function (e) {\n    // A right-click of yours only: a page can dispatch one itself.\n    if (!e.isTrusted) return;\n    var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeSelection;\n    if (!relay) return;\n    var el = document.activeElement;\n    var text = read();\n    // On a link, the words selected must be on that link (#2532): a\n    // selection left elsewhere on the page is no part of its menu.\n    var link = e.target && e.target.closest ? e.target.closest('a[href]') : null;\n    if (link && text && !(el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT'))) {\n      var s = document.getSelection();\n      var on = false;\n      try { on = !!(s && s.rangeCount && s.getRangeAt(0).intersectsNode(link)); } catch (x) {}\n      if (!on) text = '';\n    }\n    // An address is short; a page selected whole is not one.\n    relay.postMessage({ text: text.length > 2048 ? '' : text });\n  }, true);\n})();";
}

internal static class SelectedAddress
{
    public static readonly TimeInterval fresh = 1;

    private static Uri? web(Uri? url)
    {
        if (!((url is { } __swiftOptional2) && new[] { "http", "https" }.contains((__swiftOptional2.scheme?.lowercased() ?? "")) && (__swiftOptional2.host()?.isEmpty == false)))
        {
            return null;
        }
        return __swiftOptional2;
    }
}
