// Generated from Sources/Search/ExtensionPopup.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionPopup : NSObject, WKUIDelegate, WKNavigationDelegate, NSPopoverDelegate
{
    private NSPopover? popover;

    private WKWebView? web;

    private PopupPage? page;

    private Timer? measuring;

    public string? extensionID;

    private (string id, DateTimeOffset at)? closedByButton;

    public WKWebView? view
    {
        get
        {
            return web;
        }
    }

    public Browser? browser(string @for)
    {
        return ((extensionID == @for) ? page?.browser : null);
    }

    public void webView(WKWebView webView, string queryPermission, WKSecurityOrigin forOrigin, Action<WKPermissionDecision> completionHandler)
    {
        completionHandler(Browser.extensionPermission(queryPermission, origin: forOrigin, @in: webView));
    }

    public void displayCapture(WKWebView web, WKSecurityOrigin origin, WKFrameInfo frame, bool systemAudio, Action<long> decisionHandler)
    {
        decisionHandler(ExtensionCapture.shared.displayDecision(@for: web));
    }

    public bool isUp
    {
        get
        {
            return (popover?.isShown == true);
        }
    }

    public Dictionary<string, Any> placement = new Dictionary<string, Any> {  };

    private bool shown = false;

    public static void forget(string id)
    {
        lastSize[id] = null;
    }

    public void close()
    {
        measuring?.invalidate();
        measuring = null;
        var closing = popover;
        forget();
        closing?.performClose(null);
    }

    private void forget()
    {
        if ((page is { } __swiftOptional4))
        {
            owner?.controller.didCloseTab(__swiftOptional4, windowIsClosing: false);
        }
        owner = null;
        page = null;
        popover = null;
        web = null;
        extensionID = null;
        button = null;
    }

    public static readonly string preferred = "() => {\n  const d = document.documentElement, v = document.compatMode === \"BackCompat\" ? document.body : d;\n  if (!v) return null;\n  const m = window.__searchSizing || (window.__searchSizing = {});\n  const saved = d.getAttribute(\"style\");\n  const back = () => saved === null ? d.removeAttribute(\"style\") : d.setAttribute(\"style\", saved);\n  // The overflow the view takes: the root's, or the body's handed up.\n  const root = getComputedStyle(d), body = document.body && getComputedStyle(document.body);\n  const view = root.overflowX === \"visible\" && root.overflowY === \"visible\" && body ? body : root;\n  const bar = innerWidth - v.clientWidth, barAcross = innerHeight - v.clientHeight;\n  const across = view.overflowX === \"scroll\" ? barAcross : 0;\n  let gutter = view.overflowY === \"scroll\" ? bar : 0;\n  const box = d.getBoundingClientRect();\n  // A width the page sets for itself shows as one the view doesn't\n  // have, excluding its scrollbar; one equal to the view is either\n  // filling it or the width it was given last time, remembered.\n  let w;\n  if (Math.abs(box.width - v.clientWidth) > 1) w = m.w = box.width;\n  else if (m.w && Math.abs(m.w - v.clientWidth) <= 1) w = m.w;\n  else {\n    d.style.setProperty(\"width\", \"min-content\", \"important\");\n    const narrowest = d.getBoundingClientRect().width;\n    back();\n    w = narrowest >= 100 ? narrowest : Math.max(narrowest, d.scrollWidth);\n  }\n  const below = (root) => {\n    let bottom = 0, n = 0;\n    const walk = (el) => {\n      for (const c of el.children) {\n        if (++n > 3000) return;\n        const s = getComputedStyle(c);\n        if (s.display === \"none\") continue;\n        const r = c.getBoundingClientRect();\n        if (r.width > 0 && r.height > 0) bottom = Math.max(bottom, r.bottom);\n        if (s.overflowY === \"visible\" && s.overflowX === \"visible\") walk(c);\n      }\n    };\n    walk(root);\n    return bottom + scrollY;\n  };\n  let width;\n  const lay = () => {\n    back();\n    width = Math.min(800, Math.max(25, Math.ceil(w + gutter)));\n    d.style.setProperty(\"width\", (width - gutter) + \"px\", \"important\");\n    // The height it names for itself, if it names one: one that is\n    // not what its content spans. Equal to the view inside its scroll\n    // bar, it either fills the view (100%) or\n    // is the height it named last time, remembered. Its content's\n    // height alone is never remembered: the popup, grown to it, kept\n    // it when the content got shorter.\n    const viewportHeight = v.clientHeight;\n    let h = d.getBoundingClientRect().height;\n    d.style.setProperty(\"height\", \"auto\", \"important\");\n    // Keep a minimum the page asks for. A percentage of the viewport\n    // just fills the room given, so it doesn't set the popup's size.\n    if (getComputedStyle(d).minHeight.includes(\"%\")) d.style.setProperty(\"min-height\", \"0\", \"important\");\n    const content = d.getBoundingClientRect().height;\n    if (Math.abs(h - content) <= 1) { m.h = 0; h = content; }\n    else if (Math.abs(h - viewportHeight) > 1) m.h = h;\n    else h = m.h && Math.abs(m.h - viewportHeight) <= 1 ? m.h : content;\n    // What hangs out of the body below it (a list positioned under a\n    // body of fixed height) counts too, as in Chrome's measure; not\n    // what a box that scrolls or clips keeps inside it.\n    if (document.body && v === d) h = Math.max(h, below(document.body));\n    return h;\n  };\n  let h = lay();\n  // Taller than the popup: it scrolls, and a scroll bar shown always\n  // takes its room across.\n  if (gutter !== bar && h + across > 600) { gutter = bar; h = lay(); }\n  back();\n  return [width, Math.min(600, Math.max(25, Math.ceil(h + across)))];\n}";

    public static readonly string reach = "((key) => {\n  const d = document.documentElement, v = document.compatMode === \"BackCompat\" ? document.body : d;\n  if (!v) return null;\n  if (key === \"height\") return d.scrollHeight;\n  const own = d.getBoundingClientRect().width, gutter = innerWidth - v.clientWidth;\n  if (own > v.clientWidth + 1) return own + gutter;\n  const saved = d.getAttribute(\"style\");\n  d.style.setProperty(\"width\", \"min-content\", \"important\");\n  const narrowest = d.getBoundingClientRect().width;\n  saved === null ? d.removeAttribute(\"style\") : d.setAttribute(\"style\", saved);\n  return (narrowest >= 100 ? narrowest : Math.max(narrowest, d.scrollWidth)) + gutter;\n})";

    public void webViewDidClose(WKWebView webView)
    {
        close();
    }

    public WKWebView? webView(WKWebView webView, WKWebViewConfiguration createWebViewWith, WKNavigationAction @for, WKWindowFeatures windowFeatures)
    {
        leave(@for: @for.request.url);
        return null;
    }
}

internal sealed class PopupPage : NSObject, WKWebExtensionTab
{
    public PopupPage(WKWebView web, Browser? browser = null)
    {
        this.web = web;
        this.browser = browser;
    }

    public long indexInWindow(WKWebExtensionContext @for)
    {
        return NSNotFound;
    }

    public WKWebView? webView(WKWebExtensionContext @for)
    {
        return web;
    }

    public string? title(WKWebExtensionContext @for)
    {
        return web?.title;
    }

    public Uri? url(WKWebExtensionContext @for)
    {
        return web?.url;
    }

    public bool isSelected(WKWebExtensionContext @for)
    {
        return false;
    }

    public async Task close(WKWebExtensionContext @for)
    {
        ExtensionPopup.shared.close();
    }
}
