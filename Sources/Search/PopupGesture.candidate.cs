// Generated from Sources/Search/PopupGesture.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct PopupGesture
{
    public PopupGesture() { }

    private string? origin;

    private bool recorded = false;

    private TimeInterval time = 0;

    private bool consumed = false;

    private bool handed = false;

    private bool onPage = false;

    private bool input = false;

    private bool menu = false;

    public bool middle = false;

    public bool command = false;

    public bool shift = false;

    public bool behind
    {
        get
        {
            return (((middle || command)) && (!shift));
        }
    }

    public bool held
    {
        get
        {
            return (command || shift);
        }
    }

    public bool pointer = false;

    public Uri? link;

    private long serial = 0;

    private (long serial, Guid tab)? made;

    public void @record(string? origin, string kind, bool mainFrame = false, bool command = false, bool shift = false, bool pointer = false, Uri? link = null, TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        var pressedMiddle = (kind == "middle");
        var kind = (pressedMiddle ? "input" : kind);
        if ((kind != "input") && input && (this.origin == origin) && (now >= time) && ((now - time) <= 5))
        {
            if ((kind == "menu"))
            {
                menu = true;
                this.pointer = false;
            }
            if ((this.link == null))
            {
                this.link = link;
            }
            return;
        }
        this.origin = origin;
        serial += 1;
        recorded = true;
        time = now;
        consumed = false;
        handed = false;
        onPage = mainFrame;
        input = (kind != "click");
        menu = (kind == "menu");
        middle = pressedMiddle;
        this.command = command;
        this.shift = shift;
        this.pointer = (pointer && (kind != "menu"));
        this.link = link;
    }

    public bool take(string? origin, bool mainFrame = false, TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        if (!(recorded && ((mainFrame || (((origin != null) && (this.origin == origin))))) && (!consumed) && (now >= time) && ((now - time) <= 5)))
        {
            return false;
        }
        consumed = true;
        return true;
    }

    public bool spent(TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        return (((recorded && consumed) && (now >= time)) && ((now - time) <= 5));
    }

    public bool recent(TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        return ((recorded && (now >= time)) && ((now - time) <= 5));
    }

    public bool takeHandOff(string? origin, TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        if (!(recorded && (origin != null) && ((this.origin == origin) || onPage) && (!handed) && (now >= time) && ((now - time) <= 5)))
        {
            return false;
        }
        handed = true;
        return true;
    }

    public void clear()
    {
        var serial = serial;
        this = new PopupGesture();
        this.serial = serial;
    }

    public void opened(Guid tab)
    {
        made = (serial, tab);
    }

    public Guid? claim(TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        if (!(recorded && (now >= time) && ((now - time) <= 5)))
        {
            return null;
        }
        if (consumed && (made is { } __swiftOptional1) && (__swiftOptional1.serial == serial))
        {
            return __swiftOptional1.tab;
        }
        consumed = true;
        return null;
    }

    public void menuClosed(TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        if (!(menu))
        {
            return;
        }
        menu = false;
        if (!(recorded && (!consumed) && (now >= time)))
        {
            return;
        }
        time = now;
    }

    public static string? originKey(string scheme, string host, long port)
    {
        if (!((!scheme.isEmpty) && (!host.isEmpty)))
        {
            return null;
        }
        return $"{(scheme)}://{(host)}:{(port)}";
    }
}

internal sealed class PopupGestureRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officePopupGesture";

    public static readonly string script = "(() => {\n  const keys = new Set();\n  function note(e) {\n    if (!e.isTrusted) return;\n    if (e.type === 'keydown' && (e.key === 'Escape' ||\n        ['Shift', 'Control', 'Alt', 'Meta'].includes(e.key))) return;\n    if (e.type === 'keydown') keys.add(e.code || e.key);\n    if (e.repeat) return;\n    // Enter can produce trusted clicks while held; those clicks have no\n    // repeat flag. The initial keydown already supplied their one grant.\n    if (e.type === 'click' && e.detail === 0 && keys.size) return;\n    // And the keys held for it, which say where its window goes (#1888);\n    // for a press of the mouse, '+mouse' and the link it was on, if any\n    // (see PopUnders), after a line break.\n    // A click Enter or Space makes on a focused link or button has no\n    // count of presses (detail 0): a key's, not the mouse's.\n    const mouse = e.type === 'mousedown' || e.type === 'contextmenu' || (e.type === 'click' && e.detail > 0);\n    let href = '';\n    if (mouse || e.key === 'Enter') {\n      for (const el of (typeof e.composedPath === 'function' ? e.composedPath() : [])) {\n        const tag = el.tagName ? el.tagName.toLowerCase() : '';\n        if (tag !== 'a' && tag !== 'area') continue;\n        try { href = typeof el.href === 'string' ? el.href : new URL(el.href.baseVal, el.baseURI).href; } catch (x) {}\n        break;\n      }\n    }\n    // A menu can open the link in another browser. Never offer an\n    // address cut off at the relay's limit.\n    if (e.type === 'contextmenu' && href.length > 2000) href = '';\n    window.webkit.messageHandlers.officePopupGesture.postMessage(\n      (e.type === 'click' ? 'click' : e.type === 'contextmenu' ? 'menu'\n        : e.type === 'mousedown' && e.button === 1 ? 'middle' : 'input')\n      + (e.metaKey ? '+cmd' : '') + (e.shiftKey ? '+shift' : '') + (mouse ? '+mouse' : '')\n      + (href ? '\\n' + href.slice(0, 2000) : ''));\n  }\n  addEventListener('mousedown', note, true);\n  addEventListener('keydown', note, true);\n  addEventListener('click', note, true);\n  addEventListener('contextmenu', note, true);\n  addEventListener('keyup', e => { if (e.isTrusted) keys.delete(e.code || e.key); }, true);\n  addEventListener('blur', e => { if (e.isTrusted && e.target === window) keys.clear(); }, true);\n})();";

    public static void install(WKUserContentController on)
    {
        on.add(new PopupGestureRelay(), contentWorld: Web.world, name: name);
    }
}
