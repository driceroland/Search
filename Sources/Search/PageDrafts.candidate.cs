// Generated from Sources/Search/PageDrafts.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class PageDrafts : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeDrafts";

    public static readonly string script = "(() => {\n  if (globalThis.__officeDrafts) return;\n  // Keeping an editor alive can retain its entire former view on a\n  // single-page site. Track the editor weakly. The marker in Search's\n  // world keeps its wrapper identifiable while the field is on the page.\n  const marker = Symbol();\n  const fields = new Set();\n  let registered = false;\n  function eligible(el) {\n    return el instanceof HTMLTextAreaElement || el.isContentEditable ||\n      (el instanceof HTMLInputElement && ['text','email','url','tel','number'].includes(el.type));\n  }\n  function register() {\n    if (registered || !fields.size) return;\n    registered = true;\n    window.webkit.messageHandlers.officeDrafts.postMessage(true);\n  }\n  document.addEventListener('input', event => {\n    if (!event.isTrusted) return;\n    // An edit inside an open shadow root reaches the document as an\n    // edit on its host. Only ask for the event path in that case.\n    const el = event.target?.shadowRoot ? event.composedPath()[0] : event.target;\n    if (!el || fields.has(el[marker])) return;\n    if (!eligible(el)) return;\n    for (const old of fields) if (!old.deref()) fields.delete(old);\n    el[marker] = new WeakRef(el);\n    fields.add(el[marker]);\n    register();\n  }, true);\n  globalThis.__officeDrafts = () => {\n    for (const ref of fields) {\n      const el = ref.deref();\n      if (el && !el.isConnected) continue;\n      if (el && eligible(el) && (el.isContentEditable ? el.textContent.trim() :\n          el.value.trim() && el.value !== el.defaultValue)) return true;\n      fields.delete(ref);\n    }\n    // Only live, disconnected editors remain. None currently blocks sleep.\n    if (fields.size) return null;\n    registered = false;\n    return false;\n  };\n  window.addEventListener('pageshow', event => {\n    if (event.persisted) { registered = false; register(); }\n  });\n})();";
}
