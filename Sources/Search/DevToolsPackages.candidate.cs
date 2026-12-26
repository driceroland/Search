// Generated from Sources/Search/DevToolsPackages.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct DevToolsOffer
{
    public record struct Item(string id, string title)
    {
        public string id { get; init; } = id;
        public string title { get; init; } = title;
    }

    public readonly string id;

    public readonly string name;

    public readonly string summary;

    public readonly List<string> adds;

    public readonly long version;

    public readonly string display;

    public readonly Uri url;

    public readonly string sha256;

    public readonly long size;

    public readonly string binary;

    public readonly long api;

    public readonly List<Item> menu;

    public string identifier
    {
        get
        {
            return (DevToolsPackages.identifierPrefix + id);
        }
    }
}

internal sealed class DevToolsPackages : ObservableObject
{
    public List<DevToolsOffer> offered = new List<DevToolsOffer> {  };

    public Dictionary<string, State> states = new Dictionary<string, State> {  };

    public long revision = 0;

    public static Uri folder
    {
        get
        {
            return Store.folder.appendingPathComponent("DevTools", isDirectory: true);
        }
    }

    public record struct Installed(DevToolsOffer offer, Uri bundle)
    {
        public DevToolsOffer offer { get; init; } = offer;
        public Uri bundle { get; init; } = bundle;
        public Uri folder
        {
            get
            {
                return bundle.deletingLastPathComponent();
            }
        }
    }

    private Dictionary<string, Installed>? scanned;

    private void rescan()
    {
        scanned = null;
        objectWillChange.send();
        foreach (var browser in Browsers.all)
        {
            browser.objectWillChange.send();
        }
    }

    public Dictionary<string, SearchDevToolsPlugin> loaded = new Dictionary<string, SearchDevToolsPlugin> {  };

    private Dictionary<string, DevToolsHostBridge> bridges = new Dictionary<string, DevToolsHostBridge> {  };

    public static bool idle
    {
        get
        {
            return shared.loaded.isEmpty;
        }
    }

    private Dictionary<ObjectIdentifier, Held> tabs = new Dictionary<ObjectIdentifier, Held> {  };

    private void remember(Tab tab, WKWebView web)
    {
        tabs[new ObjectIdentifier(web)] = new Held(tab: tab);
    }

    public SearchDevToolsPlugin? standIn;

    public void invalidate()
    {
        revision += 1;
    }

    public static void heard(URLResponse response, WKWebView @for)
    {
        if (!((!idle)))
        {
            return;
        }
        shared.loaded.values.forEach((__swiftArg8_0) => __swiftArg8_0.didReceiveResponse(response, webView: @for));
    }

    public static void unload(WKWebView web)
    {
        if (!((!idle)))
        {
            return;
        }
        foreach (var bridge in shared.bridges.values)
        {
            bridge.stopExtensionPanels(@in: web);
            bridge.awake.remove(new ObjectIdentifier(web));
        }
        shared.tabs[new ObjectIdentifier(web)] = null;
        shared.loaded.values.forEach((__swiftArg9_0) => __swiftArg9_0.tabWillUnload(webView: web));
    }

    public static void documentChanged(WKWebView web)
    {
        if (!((!idle)))
        {
            return;
        }
        foreach (var bridge in shared.bridges.values)
        {
            bridge.extensionDocumentChanged(@in: web);
        }
    }

    public bool take(string item, Browser @in)
    {
        if (!((takenKeys[item] != null)))
        {
            return false;
        }
        open(item, @in: @in);
        return true;
    }

    public bool packageOpen(WKWebView on)
    {
        return loaded.values.contains((__swiftArg12_0) => __swiftArg12_0.isOpen(webView: on));
    }

    private Dictionary<ObjectIdentifier, DateTimeOffset> releasedUntil = new Dictionary<ObjectIdentifier, DateTimeOffset> {  };

    private void close(SearchDevToolsPlugin plugin, WKWebView on)
    {
        plugin.close(webView: on);
        releasedUntil[new ObjectIdentifier(on)] = DateTimeOffset.UtcNow.addingTimeInterval(0.6);
    }

    private Dictionary<string, Task<void, Never>> installing = new Dictionary<string, Task<void, Never>> {  };

    private Dictionary<string, DevToolsOffer> removed = new Dictionary<string, DevToolsOffer> {  };

    public void cancel(string id)
    {
        installing[id]?.cancel();
    }
}

internal sealed class DevToolsHostBridge : NSObject, SearchDevToolsExtensionHost
{
    public readonly string id;

    public readonly WKContentWorld isolatedWorld;

    private DeveloperExtensionPanels? extensionSession;

    public DevToolsHostBridge(string id)
    {
        this.id = id;
        isolatedWorld = WKContentWorld.world(name: $"Search Developer {(id)}");
    }

    public URLSession ephemeralSession()
    {
        return ProxyNetwork.kept($"devtools-{(id)}", () => { var configuration = URLSessionConfiguration.ephemeral; configuration.httpCookieStorage = null; configuration.httpShouldSetCookies = false; configuration.urlCache = null; configuration.urlCredentialStorage = null; configuration.timeoutIntervalForRequest = 10; configuration.timeoutIntervalForResource = 60; ProxyNetwork.stamp(configuration); return new URLSession(configuration: configuration, @delegate: DevToolsRedirects.shared, delegateQueue: null); });
    }

    public void keepAwake(bool on, WKWebView webView)
    {
        if (on)
        {
            awake.insert(new ObjectIdentifier(webView));
        }
        else
        {
            awake.remove(new ObjectIdentifier(webView));
        }
    }

    public bool isPrivate(WKWebView webView)
    {
        return (tab(webView)?.shy ?? (!webView.configuration.websiteDataStore.isPersistent));
    }

    public void rearm(WKWebView webView)
    {
        tab(webView)?.rearm();
    }

    public void invalidate()
    {
        DevToolsPackages.shared.invalidate();
    }

    private Tab? tab(WKWebView web)
    {
        return DevToolsPackages.shared.tab(@for: web);
    }
}

internal struct DevToolsStage : ViewModifier
{
    public DevToolsStage() { }

    public Browser browser;

    private record struct Hosted(NSView view) : NSViewRepresentable
    {
        public NSView view { get; init; } = view;
        public NSView makeNSView(Context context)
        {
            return view;
        }

        public void updateNSView(NSView nsView, Context context)
        {
        }
    }

    private record struct DockSeam(bool vertical, double sign, double length, bool resizable, Action<double> resize) : View
    {
        public bool vertical { get; init; } = vertical;
        public double sign { get; init; } = sign;
        public double length { get; init; } = length;
        public bool resizable { get; init; } = resizable;
        public Action<double> resize { get; init; } = resize;
        private double? start;

        private bool over = false;
    }
}

internal struct DevToolsPackageList : View
{
    public DevToolsPackageList() { }

}
