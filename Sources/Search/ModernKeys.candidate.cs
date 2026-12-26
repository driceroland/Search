// Generated from Sources/Search/ModernKeys.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ModernKeys
{
    public struct Binding
    {
        public readonly List<string> keys;

        public readonly string title;

        public readonly Action<Browser> run;

        public Binding(List<string> keys, string title, Action<Browser> run)
        {
            this.keys = keys;
            this.title = title;
            this.run = run;
        }
    }

    public static readonly List<Binding> bindings = new List<Binding> { new Binding(new[] { "J" }, "Next tab", (__swiftArg1_0) => __swiftArg1_0.step(1)), new Binding(new[] { "K" }, "Previous tab", (__swiftArg2_0) => __swiftArg2_0.step((-1))), new Binding(new[] { "D" }, "Close tab", (__swiftArg3_0) => __swiftArg3_0.closeFront()), new Binding(new[] { "V" }, "Enter or leave Split View", (__swiftArg4_0) => __swiftArg4_0.splitKey()), new Binding(new[] { "/", "Space" }, "Open search in a new tab", (__swiftArg5_0) => __swiftArg5_0.launch()) };

    public static HashSet<string> availableKeys(Browser @in)
    {
        return new Set(new Mode(@in).keys);
    }

    public static readonly string pageScript = "window.addEventListener('keydown', e => {\n  const state = globalThis.__searchModernKeys;\n  if (!state?.keys.size || !e.isTrusted || e.isComposing || e.defaultPrevented || e.metaKey ||\n      e.ctrlKey || e.shiftKey || e.altKey || e.getModifierState('CapsLock')) return;\n  const key = e.key === ' ' ? 'space' : e.key;\n  if (!state.keys.has(key)) return;\n  const body = document.body, root = document.documentElement;\n  const background = node => node === body || node === root;\n  if (!body || !background(e.composedPath()[0]) || !background(document.activeElement) ||\n      document.designMode === 'on' || body.isContentEditable || root.matches(':focus-within') ||\n      body.hasAttribute('aria-activedescendant') || body.getAttribute('role') === 'textbox') return;\n  if (key === 'space') {\n    e.preventDefault();\n    if (!e.repeat) window.webkit.messageHandlers.officeForms.postMessage({kind: 'navigationKey', key, revision: state.revision});\n    return;\n  }\n  setTimeout(() => {\n    if (e.defaultPrevented || e.repeat || globalThis.__searchModernKeys?.revision !== state.revision) return;\n    window.webkit.messageHandlers.officeForms.postMessage({kind: 'navigationKey', key, revision: state.revision});\n  }, 0);\n}, false);";
}
