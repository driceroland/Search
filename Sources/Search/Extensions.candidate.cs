// Generated from Sources/Search/Extensions.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Installed(string id, string name, string version, bool enabled, bool fromStore, List<string> permissions, bool? pinned = null, string? source = null, string? fromApp = null, string? heldUpdate = null)
{
    public string id { get; init; } = id;
    public bool sourceKeepsID
    {
        get
        {
            if (!((source is { } __swiftOptional1) && (!fromStore) && (!id.hasPrefix)("local-")))
            {
                return true;
            }
            return (Crx.unpackedID(@for: new URL(fileURLWithPath: __swiftOptional1, isDirectory: true)) == id);
        }
    }
}

internal sealed class Extensions : NSObject, ObservableObject
{
    private static Dictionary<Guid, Extensions> owners = new Dictionary<Guid, Extensions> {  };

    public static Extensions shared
    {
        get
        {
            return of(Profile.personalID);
        }
    }

    public static Extensions front
    {
        get
        {
            return of((Browsers.front?.profileID ?? Profile.personalID));
        }
    }

    public static Extensions? importTarget(Guid? choice, Guid from)
    {
        if (!(separate))
        {
            return shared;
        }
        var id = (choice ?? from);
        if (!(Profiles.shared.list.contains(where: (__swiftArg3_0) => (__swiftArg3_0.id == id))))
        {
            return null;
        }
        return of(id);
    }

    public readonly Guid profile;

    public readonly UserDefaults defaults;

    public Dictionary<Uri, string> askedDownloads = new Dictionary<Uri, string> {  };

    public Dictionary<string, HashSet<string>> ownDownloads = new Dictionary<string, HashSet<string>> {  };

    private bool startingUp = false;

    private bool retired = false;

    private readonly WKWebsiteDataStore websites;

    public List<Browser> browsers
    {
        get
        {
            return (Self.separate ? Browsers.all.filter((__swiftArg4_0) => (__swiftArg4_0.profileID == profile)) : Browsers.all);
        }
    }

    public string scoped(string id)
    {
        return ((profile == Profile.personalID) ? id : ((profile.uuidString + ":") + id));
    }

    public void attach(WKWebViewConfiguration configuration)
    {
        configuration.webExtensionController = controller;
        recovery.attach(configuration.userContentController);
    }

    public readonly WKWebExtensionController controller;

    private readonly DateTimeOffset controllerMade;

    public List<Installed> installed = new List<Installed> {  };

    public Dictionary<string, WKWebExtensionContext> contexts = new Dictionary<string, WKWebExtensionContext> {  };

    public long actionsChanged = 0;

    public Dictionary<string, List<string>> errors = new Dictionary<string, List<string>> {  };

    public Dictionary<string, string> notStarted = new Dictionary<string, string> {  };

    public void buttonsChanged()
    {
        actionsChanged += 1;
    }

    private Dictionary<Tab.ID, ExtensionTab> adapters = new Dictionary<Tab.ID, ExtensionTab> {  };

    private Dictionary<ObjectIdentifier, List<Tab.ID>> orders = new Dictionary<ObjectIdentifier, List<Tab.ID>> {  };

    private Dictionary<Tab.ID, List<AnyCancellable>> watching = new Dictionary<Tab.ID, List<AnyCancellable>> {  };

    public Dictionary<string, Dictionary<Tab.ID, ClickGrant>> clickGrants = new Dictionary<string, Dictionary<Tab.ID, ClickGrant>> {  };

    private Dictionary<ObjectIdentifier, ExtensionWindow> windows = new Dictionary<ObjectIdentifier, ExtensionWindow> {  };

    private Dictionary<ObjectIdentifier, List<AnyCancellable>> following = new Dictionary<ObjectIdentifier, List<AnyCancellable>> {  };

    private Dictionary<Tab.ID, (ObjectIdentifier window, Dictionary<string, List<Tab.ID>> orders)> inTransit = new Dictionary<Tab.ID, (ObjectIdentifier window, Dictionary<string, List<Tab.ID>> orders)> {  };

    public bool started = false;

    private List<Action> onStarted = new List<Action> {  };

    private Dictionary<Guid, (HashSet<string> ids, Action then)> onLoaded = new Dictionary<Guid, (HashSet<string> ids, Action then)> {  };

    public Dictionary<ObjectIdentifier, Dictionary<string, WeakView>> anchors = new Dictionary<ObjectIdentifier, Dictionary<string, WeakView>> {  };

    public static Uri folder
    {
        get
        {
            return Store.folder.appendingPathComponent("Extensions", isDirectory: true);
        }
    }

    public static readonly string scheme = "chrome-extension";

    public static readonly string formerScheme = "webkit-extension";

    private static string suite(Guid profile)
    {
        return ((("com.officecommun.search.extensions." + ((Store.world ?? "main"))) + ".") + profile.uuidString);
    }

    private Uri list
    {
        get
        {
            return Self.root(profile).appendingPathComponent("installed.json");
        }
    }

    public static Uri folder(string @for)
    {
        return folder.appendingPathComponent(@for, isDirectory: true);
    }

    public Uri package(string id)
    {
        return Self.root(profile).appendingPathComponent(id, isDirectory: true);
    }

    private Uri stagingFolder(string @for)
    {
        return Self.root(profile).appendingPathComponent($".staging-{(@for)}-{(Guid.NewGuid().uuidString)}", isDirectory: true);
    }

    private static readonly void registerScheme = WKWebExtension.MatchPattern.registerCustomURLScheme(Extensions.scheme);

    private bool listWritable = true;

    public static readonly TimeInterval externalStartupLimit = 3;

    private static readonly string workersKey = "extensions.workers";

    private string workers
    {
        get
        {
            return ((new[] { ExtensionShims.version } + installed.map)((__swiftArg13_0) => $"{(__swiftArg13_0.id)} {(__swiftArg13_0.version)}").sorted()).joined(separator: "\n");
        }
    }

    private void workersChanged()
    {
        defaults.removeObject(forKey: Extensions.workersKey);
    }

    private bool seen(Tab tab)
    {
        return ((!tab.shy) || tab.carriesExtensions);
    }

    public bool seen(Tab tab, WKWebExtensionContext @for)
    {
        return (seen(tab) && (((!tab.shy) || @for.hasAccessToPrivateData)));
    }

    public List<Tab> visibleTabs(Browser of, WKWebExtensionContext @for)
    {
        return of.tabs.filter((__swiftArg15_0) => seen(__swiftArg15_0, @for: @for));
    }

    private Dictionary<ObjectIdentifier, (Tab.ID id, bool shy)> peeksShown = new Dictionary<ObjectIdentifier, (Tab.ID id, bool shy)> {  };

    private Dictionary<string, List<Tab.ID>> visibleOrders(List<Tab.ID> order)
    {
        return contexts.mapValues((context) => { var open = context.openTabs; return order.filter((id) => (adapters[id].map((__swiftArg22_0) => open.contains(__swiftArg22_0)) ?? false)); });
    }

    private record struct Batch(Dictionary<Tab.ID, Browser>? homes, Dictionary<ObjectIdentifier, Dictionary<string, Dictionary<Tab.ID, long>>> places);

    private Batch? batch;

    public ExtensionTab? activeAdapter(WKWebExtensionContext @for)
    {
        return browser.flatMap((__swiftArg25_0) => activeAdapter(of: __swiftArg25_0, @for: @for));
    }

    public void focused(Browser browser)
    {
        if (!((following[new ObjectIdentifier(browser)] != null)))
        {
            return;
        }
        controller.didFocusWindow(window(of: browser));
    }

    public void openedAside(Tab tab)
    {
        if (!(seen(tab) && aside.insert(tab.id).inserted))
        {
            return;
        }
        var adapter = adapter(@for: tab);
        adapter.aside = true;
        foreach (var context in contexts.values)
        {
            context.didOpenTab(adapter);
        }
        watch(tab);
    }

    private void failed(string id, long ticket, Error because)
    {
        if (!((loadTickets[id] == ticket) && installed.contains(where: (__swiftArg30_0) => ((__swiftArg30_0.id == id) && __swiftArg30_0.enabled))))
        {
            return;
        }
        notStarted[id] = Extensions.reason(because);
    }

    public static string? cantDo(Dictionary<string, Any> manifest, long macOS = ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    {
        var limits = new[] { blocking(manifest), wasm(manifest, macOS: macOS) }.compactMap((__swiftArg31_0) => __swiftArg31_0);
        return (limits.isEmpty ? null : limits.joined(separator: " "));
    }

    private void save()
    {
        if (!((!retired)))
        {
            return;
        }
        InstalledList.write(installed, to: list, writable: listWritable);
    }

    private Dictionary<string, ExtensionWorkerRestarts> restarts = new Dictionary<string, ExtensionWorkerRestarts> {  };

    private Dictionary<string, DateTimeOffset> checkedAt = new Dictionary<string, DateTimeOffset> {  };

    private Dictionary<string, List<DateTimeOffset>> failures = new Dictionary<string, List<DateTimeOffset>> {  };

    private Dictionary<string, NSHashTable<WKWebExtension.MessagePort>> nativePorts = new Dictionary<string, NSHashTable<WKWebExtension.MessagePort>> {  };

    private Dictionary<string, long> loadTickets = new Dictionary<string, long> {  };

    public string? installReason(string id)
    {
        if ((installing.remove(id) != null))
        {
            return "install";
        }
        return (loadedBefore.contains(id) ? "update" : null);
    }

    public Dictionary<string, DateTimeOffset> loadedAt = new Dictionary<string, DateTimeOffset> {  };

    public void keepsSessionRules(string id, bool any)
    {
        if (any)
        {
            defaults.set(true, forKey: $"extensions.kept.{(id)}");
        }
        else
        {
            defaults.removeObject(forKey: $"extensions.kept.{(id)}");
        }
    }

    public void workerStarted(string id)
    {
        restarts[id]?.started(at: DateTimeOffset.UtcNow);
    }

    public record struct RecordedError(string domain, long code, string text, Dictionary<string, Any> userInfo)
    {
        public string domain { get; init; } = domain;
        public long code { get; init; } = code;
        public string text { get; init; } = text;
        public Dictionary<string, Any> userInfo { get; init; } = userInfo;
    }

    private Dictionary<string, NSObjectProtocol> errorWatchers = new Dictionary<string, NSObjectProtocol> {  };

    private Dictionary<string, List<NSObjectProtocol>> grantWatchers = new Dictionary<string, List<NSObjectProtocol>> {  };

    private static readonly string pinnedOrderKey = "extensions.pinnedOrder";

    private static readonly string forgettingKey = "extensions.forgetting";

    private Dictionary<string, Task<void, Never>> forgetting = new Dictionary<string, Task<void, Never>> {  };

    private static readonly string forgetScript = "localStorage.clear();\nfor (const db of await indexedDB.databases()) {\n    await new Promise(done => { const q = indexedDB.deleteDatabase(db.name); q.onsuccess = q.onerror = q.onblocked = done; });\n}\nfor (const key of await caches.keys()) await caches.delete(key);";

    public Uri? newTabPage
    {
        get
        {
            return newTabPageID.flatMap((__swiftArg48_0) => contexts[__swiftArg48_0]?.overrideNewTabPageURL);
        }
    }

    public List<Installed> newTabAskers
    {
        get
        {
            return installed.filter((__swiftArg50_0) => (__swiftArg50_0.enabled && (contexts[__swiftArg50_0.id]?.overrideNewTabPageURL != null)));
        }
    }

    public Installed? newTabUnaskedAsker
    {
        get
        {
            return newTabAskers.last((__swiftArg51_0) => (defaults.@object(forKey: $"extensions.newtab.{(__swiftArg51_0.id)}") == null));
        }
    }

    public void setNewTabPage(string? id)
    {
        foreach (var item in newTabAskers)
        {
            defaults.set((item.id == id), forKey: $"extensions.newtab.{(item.id)}");
        }
        objectWillChange.send();
    }

    public void setSettings(Dictionary<string, Any> values, string @for)
    {
        if (values.isEmpty)
        {
            defaults.removeObject(forKey: $"extensions.settings.{(@for)}");
        }
        else
        {
            defaults.set(values, forKey: $"extensions.settings.{(@for)}");
        }
    }

    public Timer? updateClock;

    public Task<void, Never>? updateRound;

    public static readonly string checkedKey = "extensions.checked";

    public static readonly string retryKey = "extensions.retry";

    public static readonly string failuresKey = "extensions.failures";

    public static readonly TimeInterval checkEvery = ((60 * 60) * 20);

    private void updatesChecked(bool failed)
    {
        var settings = defaults;
        if (failed)
        {
            var failures = (settings.integer(forKey: Extensions.failuresKey) + 1);
            settings.set(failures, forKey: Extensions.failuresKey);
            settings.set(DateTimeOffset.UtcNow.addingTimeInterval(Extensions.retryDelay(failures: failures)), forKey: Extensions.retryKey);
        }
        else
        {
            settings.set(DateTimeOffset.UtcNow, forKey: Extensions.checkedKey);
            settings.removeObject(forKey: Extensions.retryKey);
            settings.removeObject(forKey: Extensions.failuresKey);
        }
    }

    private static bool holds(Dictionary<WKWebExtension.MatchPattern, DateTimeOffset> patterns, WKWebExtension.MatchPattern pattern)
    {
        return patterns.keys.contains((__swiftArg62_0) => (__swiftArg62_0.@string == pattern.@string));
    }

    private sealed class NativeAsked
    {
        public readonly bool asks;

        public NativeAsked(WKWebExtension package, bool asks)
        {
            this.package = package;
            this.asks = asks;
        }
    }

    private static Dictionary<string, NativeAsked> nativeAsked = new Dictionary<string, NativeAsked> {  };

    public static readonly List<(string, string)> searchAnswered = new List<(string, string)> { ("userScripts", "Run scripts you add to it on websites"), ("history", "Read and change your history"), ("bookmarks", "Read and change your bookmarks"), ("downloads", "Manage your downloads"), ("privacy", "Change your privacy settings"), ("browsingData", "Clear your browsing data"), ("management", "See your other extensions"), ("notifications", "Show notifications"), ("sessions", "See your recently closed tabs"), ("topSites", "See your most visited sites"), ("readingList", "Read and change your reading list"), ("downloads.open", "Open files it downloads"), ("desktopCapture", "Record your screen or a window, when you choose what to share"), ("tabCapture", "Record a tab, when you ask it to"), ("proxy", "Send what you browse through a proxy it chooses (video calls go around it)"), ("clipboardRead", "Read what's on your clipboard") };

    public async Task<bool> ask(string install, List<string> wants, NSImage? icon, bool updating = false, string? fromApp = null, Installed? twin = null)
    {
        var destination = (Self.separate ? $"“{(Profiles.shared.profile(profile).name)}”" : "Search");
        return await ask($"Add “{(install)}” to {(destination)}?", detail: ((((fromApp.map((__swiftArg66_0) => $"From the Safari extension in “{(__swiftArg66_0)}”.\n\n") ?? "")) + ((twin.map((__swiftArg67_0) => (SafariApps.twinLine(__swiftArg67_0) + "\n\n")) ?? ""))) + ((wants.isEmpty ? "It doesn't ask for anything special." : ("It will be able to:\n• " + wants.joined)(separator: "\n• ")))), icon: icon, yes: "Add Extension", no: "Cancel", updating: updating);
    }

    public async Task<bool> ask(string proxy, string id)
    {
        return await ask($"Let “{(proxy)}” send what you browse through a proxy?", detail: "It set a proxy before Search asked about this. Whoever runs that proxy can see which sites you visit, and anything not encrypted. Video calls go around it: WebRTC sends its own traffic, so a call can still show a site your address.\n\nUntil you allow it, Search doesn't use its proxy.", icon: contexts[id]?.webExtension.icon(@for: new CGSize(width: 64, height: 64)), yes: "Allow", no: "Don't Allow");
    }

    public async Task<bool> ask(string more, WKWebExtensionContext context)
    {
        return await ask("asks for more access", detail: more, context: context);
    }

    public async Task<bool> ask(WKWebExtensionContext capture)
    {
        var name = (capture.webExtension.displayName ?? "An extension");
        return await ask($"“{(name)}” wants to record your screen or a window.", detail: $"macOS will ask what to share. Search remembers your answer for {(name)}; Settings › Extensions takes it back.", icon: capture.webExtension.icon(@for: new CGSize(width: 64, height: 64)), yes: "Continue", no: "Don't Allow");
    }

    public async Task<bool> ask(string question, string detail, WKWebExtensionContext context)
    {
        return await ask($"{((context.webExtension.displayName ?? "An extension"))} {(question)}", detail: detail, icon: context.webExtension.icon(@for: new CGSize(width: 64, height: 64)), yes: "Allow", no: "Don't Allow");
    }

    private Task<bool, Never>? question;

    public bool? answerForTests;

    public List<string> asked = new List<string> {  };

    public record struct Button(string id, string name, string label, NSImage? icon, string badge, bool enabled, bool pinned)
    {
        public string id { get; init; } = id;
        public string name { get; init; } = name;
        public string label { get; init; } = label;
        public NSImage? icon { get; init; } = icon;
        public string badge { get; init; } = badge;
        public bool enabled { get; init; } = enabled;
        public bool pinned { get; init; } = pinned;
    }

    public ObjectIdentifier? menuOwner;

    public static ObjectIdentifier menuKey(Browser? browser)
    {
        return (browser.map(ObjectIdentifier.init) ?? new ObjectIdentifier(Extensions.self));
    }

    public static readonly string menuAnchor = "__menu";

    public static Dictionary<string, DateTimeOffset> clicked = new Dictionary<string, DateTimeOffset> {  };

    public static Dictionary<string, DateTimeOffset> pressed = new Dictionary<string, DateTimeOffset> {  };

    public static Dictionary<string, DateTimeOffset> touched = new Dictionary<string, DateTimeOffset> {  };

    public static Dictionary<string, WeakWebView> touchedView = new Dictionary<string, WeakWebView> {  };

    public DateTimeOffset? pageTouched;

    private static Any? touching;

    public static bool justUsed(string id)
    {
        var latest = new[] { clicked[id], touched[id] }.compactMap((__swiftArg69_0) => __swiftArg69_0).max();
        return (latest.map((__swiftArg70_0) => (DateTimeOffset.UtcNow.timeIntervalSince(__swiftArg70_0) < 5)) ?? false);
    }

    public bool take(NSEvent @event)
    {
        foreach (var context in contexts.values)
        {
            return context.performCommand(@for: @event);
        }
        return false;
    }
}

internal sealed class WeakView
{
    public WeakView(NSView view)
    {
        this.view = view;
    }
}

internal sealed class ExtensionTab : NSObject, WKWebExtensionTab
{
    public bool aside = false;

    public ExtensionTab(Tab tab, Extensions owner)
    {
        this.tab = tab;
        this.owner = owner;
    }

    private bool @sealed(WKWebExtensionContext context)
    {
        return ((hidden(context) || Extensions.othersPage(tab?.built?.url, @for: context)) || Extensions.othersPage(tab?.address, @for: context));
    }

    private bool hidden(WKWebExtensionContext context)
    {
        return ((tab?.shy == true) && (!context.hasAccessToPrivateData));
    }

    public WKWebView? webView(WKWebExtensionContext @for)
    {
        return (@sealed(@for) ? null : tab?.built);
    }

    public string? title(WKWebExtensionContext @for)
    {
        return (hidden(@for) ? null : tab?.title);
    }

    public Uri? url(WKWebExtensionContext @for)
    {
        return (@sealed(@for) ? null : tab?.address);
    }

    public bool isSelected(WKWebExtensionContext @for)
    {
        return (aside ? (shownIn != null) : (tab?.id == browser?.activeID));
    }

    public bool isPinned(WKWebExtensionContext @for)
    {
        return (tab.map((__swiftArg74_0) => ((__swiftArg74_0.pin != null) || __swiftArg74_0.extensionPinned)) ?? false);
    }

    public bool isPlayingAudio(WKWebExtensionContext @for)
    {
        return (tab?.noisy ?? false);
    }

    public double zoomFactor(WKWebExtensionContext @for)
    {
        return checked((double)((tab?.built?.pageZoom ?? 1)));
    }

    public bool shouldGrantPermissionsOnUserGesture(WKWebExtensionContext @for)
    {
        return (!hidden)(@for);
    }

    public async Task setZoomFactor(double zoomFactor, WKWebExtensionContext @for)
    {
        checkAccess(@for);
        tab?.magnify(to: checked((double)(zoomFactor)));
    }

    public async Task loadURL(Uri url, WKWebExtensionContext @for)
    {
        checkAccess(@for);
        if (!((tab is { } __swiftOptional75)))
        {
            return;
        }
        Extensions.mayOpen(url);
        var url = Extensions.current(url);
        var here = (__swiftOptional75.built?.url ?? __swiftOptional75.address);
        if ((url.scheme == Extensions.scheme) && ((here?.scheme != Extensions.scheme) || (here?.host != url.host)) && (browser is { } __swiftOptional76))
        {
            __swiftOptional76.replace(__swiftOptional75, going: url);
            return;
        }
        __swiftOptional75.go(to: url);
    }

    public async Task reload(bool fromOrigin, WKWebExtensionContext @for)
    {
        checkAccess(@for);
        tab?.reload(fromOrigin: fromOrigin);
    }

    public async Task goBack(WKWebExtensionContext @for)
    {
        checkAccess(@for);
        tab?.back();
    }

    public async Task goForward(WKWebExtensionContext @for)
    {
        checkAccess(@for);
        tab?.forward();
    }

    public async Task close(WKWebExtensionContext @for)
    {
        checkAccess(@for);
        if (!((tab is { } __swiftOptional77)))
        {
            return;
        }
        browser?.close(__swiftOptional77);
    }
}

internal sealed class ExtensionWindow : NSObject, WKWebExtensionWindow
{
    public ExtensionWindow(Extensions owner, Browser browser)
    {
        this.owner = owner;
        this.browser = browser;
    }

    private NSWindow? nsWindow
    {
        get
        {
            return browser?.window;
        }
    }

    public void? activeTab(WKWebExtensionContext @for)
    {
        return browser.flatMap((__swiftArg80_0) => owner.activeAdapter(of: __swiftArg80_0, @for: @for));
    }

    public bool isPrivate(WKWebExtensionContext @for)
    {
        return ((browser?.privateWindow == true) || (((browser?.websitePopup == true) && (browser?.active?.shy == true))));
    }

    public async Task focus(WKWebExtensionContext @for)
    {
        if (!((browser is { } __swiftOptional82)))
        {
            return;
        }
        Browsers.show(__swiftOptional82);
    }
}

internal record struct ExtensionSlot(Browser? browser, Edge edge, long? room, bool puzzle, bool live, bool vertical, long rows) : View
{
    public static readonly double step = (26 + 2);
}

internal record struct ExtensionsAtAddress(Browser? browser, double width, bool beside, bool shown) : View
{
    public double width { get; init; } = width;
    public bool beside { get; init; } = beside;
    public static readonly double height = 28;

    public static readonly double gap = 8;

    public static readonly double narrowest = 40;

    public static readonly long most = 5;

    public static readonly double addressRoom = ((((96 + 10) + 4) + (3 * 6)) + 22);

    private record struct Placed(Browser? browser, double width, bool beside, bool shown) : View
    {
        public double width { get; init; } = width;
        public bool beside { get; init; } = beside;
        public bool shown { get; init; } = shown;
        public Extensions extensions;
    }
}

internal static class PuzzleList
{
    public static bool open(ObjectIdentifier? owner, ObjectIdentifier key, bool live)
    {
        return (live && (owner == key));
    }

    public static ObjectIdentifier? pressed(ObjectIdentifier? owner, ObjectIdentifier key, bool live)
    {
        if (!(live))
        {
            return owner;
        }
        return ((owner == key) ? null : key);
    }

    public static ObjectIdentifier? closed(ObjectIdentifier? owner, ObjectIdentifier key, bool live)
    {
        return (open(owner: owner, key: key, live: live) ? null : owner);
    }
}

private record struct ExtensionButtons(Browser? browser, Edge edge, long? room, bool puzzle, bool live, bool vertical, long rows) : View
{
    public Edge edge { get; init; } = edge;
    public Extensions extensions;

    private record struct PinnedExtensions(Browser? browser, List<Extensions.Button> buttons, List<CGRect> cells, bool plated) : View
    {
        public List<Extensions.Button> buttons { get; init; } = buttons;
        public List<CGRect> cells { get; init; } = cells;
        public Extensions extensions;
    }

    private record struct ActionButton(Extensions.Button button, bool plated, Action press) : View
    {
        public Extensions.Button button { get; init; } = button;
        public Action press { get; init; } = press;
        private bool hovering = false;

        private double corner
        {
            get
            {
                return (plated ? ((size.height * 9) / 34) : 8);
            }
        }
    }

    private record struct Anchor(string id, Browser? browser = null) : NSViewRepresentable
    {
        public string id { get; init; } = id;
        public void updateNSView(NSView view, Context context)
        {
        }
    }
}

private record struct ExtensionIcon(Extensions.Button button, double size) : View
{
    public Extensions.Button button { get; init; } = button;
    public double size { get; init; } = size;
}

private record struct ExtensionActions(string id, string name, Browser? browser, Extensions extensions) : View
{
    public string id { get; init; } = id;
    public string name { get; init; } = name;
    public Extensions extensions { get; init; } = extensions;
    public View body
    {
        get
        {
            var pinned = (extensions.installed.first((__swiftArg87_0) => (__swiftArg87_0.id == id))?.pinned ?? false);
            new SwiftUI.Button((pinned ? "Unpin" : "Pin to Toolbar"), () => extensions.setPinned(id, (!pinned)));
            if ((extensions.contexts[id]?.optionsPageURL != null))
            {
                new SwiftUI.Button("Options…", () => extensions.openOptions(id));
            }
            new SwiftUI.Button("Reload", () => extensions.reload(id));
            sites;
            new Divider();
            new SwiftUI.Button($"Remove “{(name)}”…", () => ExtensionActions.confirmRemove(id, name: name, extensions));
        }
    }
}

private record struct ExtensionMenu(Browser? browser = null) : View
{
    public Extensions extensions;

    private record struct Row(Extensions.Button button, Browser? browser = null) : View
    {
        public Extensions.Button button { get; init; } = button;
        public Extensions extensions;

        private bool hovering = false;
    }

    private record struct Tool(string symbol, string help, bool on, Action act) : View
    {
        public string symbol { get; init; } = symbol;
        public string help { get; init; } = help;
        public Action act { get; init; } = act;
        private bool hovering = false;
    }

    private struct Foot : View
    {
        public readonly string symbol;

        public readonly string title;

        public readonly Action act;

        private bool hovering = false;

        public Foot(string symbol, string title, Action act)
        {
            this.symbol = symbol;
            this.title = title;
            this.act = act;
        }
    }
}

private sealed class HiddenPage : NSObject, WKNavigationDelegate
{
    public readonly WKWebView web;

    private CheckedContinuation<bool, Never>? loaded;

    private void finish(bool ok)
    {
        loaded?.resume(returning: ok);
        loaded = null;
    }

    public void webView(WKWebView webView, WKNavigation didFinish)
    {
        finish(true);
    }

    public void webView(WKWebView webView, WKNavigation didFail, Error withError)
    {
        finish(false);
    }

    public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
    {
        finish(false);
    }
}
