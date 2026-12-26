// Generated from Sources/Search/ExtensionDevtools.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ExtensionPanelItem(string id, string extensionID, string title, string icon, string page)
{
    public string id { get; init; } = id;
    public string extensionID { get; init; } = extensionID;
    public string title { get; init; } = title;
    public string icon { get; init; } = icon;
    public string page { get; init; } = page;
}

internal record struct ExtensionPanelRegistry
{
    public ExtensionPanelRegistry() { }

    public static readonly long limit = 8;

    public List<ExtensionPanelItem> items = new List<ExtensionPanelItem> {  };

    private long made = 0;

    public void remove(string extensionID)
    {
        items.removeAll((__swiftArg2_0) => (__swiftArg2_0.extensionID == extensionID));
    }

    public ExtensionPanelItem? item(string? id)
    {
        if (!((id is { } __swiftOptional3)))
        {
            return null;
        }
        return items.first((__swiftArg4_0) => (__swiftArg4_0.id == __swiftOptional3));
    }
}

internal static class ExtensionDevtools
{
    public static readonly string probeFile = "search-devtools.html";

    public static readonly string probePage = "<!doctype html><meta charset=\"utf-8\"><title></title>\n";

    public static readonly string probeScript = "const tabs = chrome.tabs, windows = chrome.windows;\nconst query = Object.getPrototypeOf(tabs).query || tabs.query;\nconst [all, open] = await Promise.all([\n  query.call(tabs, {}),\n  windows && typeof windows.getAll === \"function\" ? Promise.resolve(windows.getAll()).catch(() => []) : [],\n]);\nconst frames = new Map((open || []).map((w) => [w.id, { left: w.left, top: w.top, width: w.width, height: w.height }]));\nreturn (all || []).map((t) => ({ id: t.id, i: t.index, w: frames.get(t.windowId) || null, u: t.url || t.pendingUrl || \"\" }));";
}

internal sealed class ExtensionDevtoolsHost : NSObject, WKNavigationDelegate
{
    public record struct Target(WKWebView web, string address, ulong generation)
    {
        public WKWebView web { get; init; } = web;
        public string address { get; init; } = address;
        public ulong generation { get; init; } = generation;
    }

    public readonly WKWebExtensionContext context;

    public readonly WKWebView web;

    public string extensionID
    {
        get
        {
            return context.uniqueIdentifier;
        }
    }

    private readonly Uri page;

    private readonly Uri probe;

    private readonly string theme;

    private enum Phase
    {
        probing,
        loading,
        ready,
        closed,
    }

    private Task<void, Never>? deadline;

    public void hide()
    {
        call("globalThis.__searchDevtools?.hide();");
    }

    public void webView(WKWebView webView, WKNavigation didFail, Error withError)
    {
        close();
    }

    public void webViewWebContentProcessDidTerminate(WKWebView webView)
    {
        close();
    }
}

internal sealed class DeveloperExtensionPanels
{
    public string? selected;

    public Dictionary<string, NSImage> icons = new Dictionary<string, NSImage> {  };

    public Action? changed;

    private Dictionary<string, AnyObject> hosts = new Dictionary<string, AnyObject> {  };

    private AnyCancellable? watch;

    private AnyCancellable? permissionWatch;

    private string theme = "default";

    public List<ExtensionPanelItem> items
    {
        get
        {
            return registry.items;
        }
    }

    public ExtensionPanelItem? selectedItem
    {
        get
        {
            return registry.item(selected);
        }
    }

    public ExtensionPanelItem? item(string? id)
    {
        return registry.item(id);
    }

    private void forget(string id)
    {
        var removed = items.filter((__swiftArg8_0) => (__swiftArg8_0.extensionID == id));
        if (!((!removed.isEmpty)))
        {
            return;
        }
        if ((selectedItem?.extensionID == id))
        {
            selected = null;
        }
        foreach (var item in removed)
        {
            icons[item.id] = null;
        }
        registry.remove(extensionID: id);
        changed();
    }
}
