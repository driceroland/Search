// Generated from Sources/Search/StatusLine.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class HoveredLink : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "link";

    public static bool on = false;

    public static readonly string off = "if (window.__searchLinks) window.__searchLinks.on = false;";

    public static readonly string script = "(() => {\n    // Turned back on over a page that already has it: the same listener\n    // speaks again rather than a second one beside it.\n    if (window.__searchLinks) { window.__searchLinks.on = true; return; }\n    const state = { on: true };\n    window.__searchLinks = state;\n    let shown = '';\n\n    function report(address) {\n        if (!state.on || address === shown) return;\n        shown = address;\n        webkit.messageHandlers.link.postMessage(address);\n    }\n\n    // The composed path reaches links inside open shadow trees, where `target` stops at the host.\n    function linkIn(path) {\n        for (const node of path) {\n            if (node.nodeType !== 1 || (node.localName !== 'a' && node.localName !== 'area')) continue;\n            // An SVG link's href is an object, and its address may be relative.\n            const href = typeof node.href === 'string' ? node.href : node.href && node.href.baseVal;\n            if (!href) continue;\n            try {\n                const address = new URL(href, node.baseURI).href;\n                // A script link goes nowhere worth showing.\n                return address.startsWith('javascript:') ? '' : address.slice(0, 600);\n            } catch {\n                return '';\n            }\n        }\n        return '';\n    }\n\n    addEventListener('mouseover', event => report(linkIn(event.composedPath())), { passive: true, capture: true });\n    // Leaving the frame altogether: there is no next element to enter.\n    addEventListener('mouseout', event => { if (!event.relatedTarget) report(''); }, { passive: true, capture: true });\n    addEventListener('pagehide', () => report(''));\n})();";
}

internal sealed class LinkStatus : ObservableObject
{
    public string? destination;

    public bool onRight = false;

    public ObjectIdentifier? page;

    private DispatchWorkItem? hiding;

    public void dismiss()
    {
        hiding?.cancel();
        hiding = null;
        if ((destination != null))
        {
            destination = null;
        }
    }
}

internal record struct LinkBubble(NSView? page = null, double leadingRoom = 0, double trailingRoom = 0) : View
{
    public LinkStatus status;
}
