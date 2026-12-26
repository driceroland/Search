// Generated from Sources/Search/SidePanel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PanelSites
{
    public record struct Own
    {
        public string name;

        public Uri url;

        public Own(string name, Uri url)
        {
            this.name = name;
            this.url = url;
        }
    }

    public static List<Own> keeping(Uri url, string title, List<Own> @in)
    {
        if (!(allowed(url) && (!listed)(url, own: @in)))
        {
            return @in;
        }
        var parts = new URLComponents(url: url, resolvingAgainstBaseURL: false);
        parts?.user = null;
        parts?.password = null;
        return (@in + new[] { new Own(name: name(@for: url, title: title), url: (parts?.url ?? url)) });
    }
}

internal enum SidePanelAnswer
{
    taken,
    noPanel,
    notHere,
}

partial class Browser
{
    public void removeFromPanel(PanelSites.Own site)
    {
        prefs.panelOwnSites.removeAll((__swiftArg6_0) => (__swiftArg6_0 == site));
    }

    public void toggleSitePanel()
    {
        if (!(prefs.sitesInPanel))
        {
            return;
        }
        if (sidePanelShown)
        {
            return closeSidePanel();
        }
        var last = new URL(@string: prefs.panelSite).flatMap((__swiftArg7_0) => (PanelSites.allowed(__swiftArg7_0) ? __swiftArg7_0 : null));
        showSiteInPanel((last ?? PanelSites.offered[0].url));
    }

    public WKWebsiteDataStore panelStore(Guid space)
    {
        return (spaces.contains(where: (__swiftArg8_0) => (__swiftArg8_0.id == space)) ? Spaces.store(@for: space) : Profiles.store(profileID));
    }

    public void sidePanelPrivacyChanged()
    {
        if ((active is { } __swiftOptional10))
        {
            sidePanelReturns(to: __swiftOptional10);
        }
        objectWillChange.send();
    }

    public static bool holdsPanel(bool shy, bool letIn)
    {
        return (shy && (!letIn));
    }
}

internal sealed class SidePanelPages : NSObject
{
    private sealed class Page
    {
        public readonly WKWebView web;

        public readonly NSObject @delegate;

        public readonly string? owner;

        public readonly Uri? first;

        public Page(WKWebView web, NSObject @delegate, string? owner = null, Uri? first = null)
        {
            this.web = web;
            this.@delegate = @delegate;
            this.owner = owner;
            this.first = first;
        }
    }

    private Dictionary<ObjectIdentifier, Page> pages = new Dictionary<ObjectIdentifier, Page> {  };

    private Dictionary<ObjectIdentifier, Dictionary<Tab.ID, SidePanelContent>> bound = new Dictionary<ObjectIdentifier, Dictionary<Tab.ID, SidePanelContent>> {  };

    private Dictionary<ObjectIdentifier, List<(Tab.ID tab, Page page)>> parked = new Dictionary<ObjectIdentifier, List<(Tab.ID tab, Page page)>> {  };

    public static readonly long keeps = 4;

    public WKWebView? web(Browser @in)
    {
        return pages[new ObjectIdentifier(@in)]?.web;
    }

    public List<WKWebView> siteViews
    {
        get
        {
            return pages.values.compactMap((__swiftArg12_0) => ((__swiftArg12_0.owner == null) ? __swiftArg12_0.web : null));
        }
    }

    public long parkedCount(Browser @in)
    {
        return (parked[new ObjectIdentifier(@in)]?.count ?? 0);
    }

    private void close(Page page)
    {
        page.web.stopLoading();
        page.web.navigationDelegate = null;
        page.web.uiDelegate = null;
        page.web.removeFromSuperview();
    }

    public void loadSite(Uri url, Guid space, Browser @in)
    {
        drop(@in: @in);
        Store.network();
        var configuration = Web.configuration(space: space, store: @in.panelStore(space));
        FrameRate.apply(to: configuration.preferences);
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false;
        var web = new WKWebView(frame: new NSRect(x: 0, y: 0, width: 380, height: 600), configuration: configuration);
        var @delegate = new SitePanelDelegate(browser: @in);
        @delegate.watch(web);
        web.navigationDelegate = @delegate;
        web.uiDelegate = @delegate;
        web.allowsMagnification = true;
        web.allowsBackForwardNavigationGestures = true;
        Web.inspectable(web);
        SidePanelPages.holdForFirstFrame(web);
        SidePanelPages.leaveKeys(web);
        Shield.shared.protect(web.configuration.userContentController);
        Shield.shared.tune(web.configuration.userContentController, @for: @in.curtain.host(of: url));
        web.load(new URLRequest(url: url));
        pages[new ObjectIdentifier(@in)] = new Page(web: web, @delegate: @delegate);
    }

    public static void showFirstFrame(WKWebView web)
    {
        if (!((web.alphaValue < 1)))
        {
            return;
        }
        NSAnimationContext.runAnimationGroup((context) => { context.duration = Motion.seconds(PageView.fadeIn); web.animator().alphaValue = 1; });
    }

    public void unbind(Tab.ID tab, Browser @in)
    {
        var key = new ObjectIdentifier(@in);
        bound[key][tab] = null;
        parked[key] = parked[key]?.filter((kept) => { if (!((kept.tab == tab))) {     return true; } close(kept.page); return false; });
    }

    public SidePanelContent? bound(Tab.ID to, Browser @in)
    {
        return bound[new ObjectIdentifier(@in)][to];
    }

    public void forget(Browser @in)
    {
        bound[new ObjectIdentifier(@in)] = null;
        parked.removeValue(forKey: new ObjectIdentifier(@in))?.forEach((__swiftArg17_0) => close(__swiftArg17_0.page));
    }
}

private sealed class SitePanelDelegate : NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate
{
    public SitePanelDelegate(Browser browser)
    {
        this.browser = browser;
    }

    public Uri? arrived;

    private NSKeyValueObservation? watching;

    private AnyCancellable? styleChanges;

    private WKUserScript? styleScript;

    private bool refreshStyleOnCommit = false;

    public static bool sameSite(Uri a, Uri b)
    {
        return (((a.scheme?.lowercased() == b.scheme?.lowercased()) && (a.host()?.lowercased() == b.host()?.lowercased())) && (a.port == b.port));
    }

    public void webView(WKWebView webView, WKNavigation didReceiveServerRedirectForProvisionalNavigation)
    {
        prepareStyle(@for: webView.url, @in: webView);
    }

    public void webView(WKWebView webView, ulong renderingProgressDidChange)
    {
        if (((renderingProgressDidChange & PageView.firstFrame) != 0))
        {
            SidePanelPages.showFirstFrame(webView);
        }
    }

    public void webView(WKWebView webView, WKNavigation didFinish)
    {
        SidePanelPages.showFirstFrame(webView);
    }

    public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
    {
        SidePanelPages.showFirstFrame(webView);
    }

    private List<WKUserScript> pageScripts = new List<WKUserScript> {  };

    public void displayCapture(WKWebView web, WKSecurityOrigin origin, WKFrameInfo frame, bool systemAudio, Action<long> decisionHandler)
    {
        decisionHandler(0);
    }

    public void webViewWebContentProcessDidTerminate(WKWebView webView)
    {
        if (!(crashes.another()))
        {
            return;
        }
        reloads += 1;
        webView.reload();
    }

    public long reloads = 0;

    public bool gaveUp
    {
        get
        {
            return crashes.gaveUp;
        }
    }
}

private sealed class PanelDelegate : NSObject, WKNavigationDelegate, WKUIDelegate
{
    public readonly Uri @base;

    private DateTimeOffset? usedTouch;

    public readonly Uri first;

    private bool loaded = false;

    public PanelDelegate(Browser browser, Uri @base, Uri first)
    {
        this.browser = browser;
        this.@base = @base;
        this.first = first;
    }

    public void webView(WKWebView webView, WKNavigation didFinish)
    {
        loaded = true;
        SidePanelPages.showFirstFrame(webView);
    }

    public void webView(WKWebView webView, ulong renderingProgressDidChange)
    {
        if (((renderingProgressDidChange & PageView.firstFrame) != 0))
        {
            SidePanelPages.showFirstFrame(webView);
        }
    }

    public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
    {
        fellThrough(withError);
    }

    public void webView(WKWebView webView, WKNavigation didFail, Error withError)
    {
        fellThrough(withError);
    }

    public void webViewWebContentProcessDidTerminate(WKWebView webView)
    {
        if (loaded)
        {
            webView.reload();
        }
        else
        {
            fellThrough(new NSError(domain: "Search", code: 1));
        }
    }

    private bool own(Uri url)
    {
        return ((url.scheme?.lowercased() == @base.scheme?.lowercased()) && (url.host?.lowercased() == @base.host?.lowercased()));
    }

    public WKWebView? webView(WKWebView webView, WKWebViewConfiguration createWebViewWith, WKNavigationAction @for, WKWindowFeatures windowFeatures)
    {
        openInTab(@for.request.url);
        return null;
    }

    public void webView(WKWebView webView, string queryPermission, WKSecurityOrigin forOrigin, Action<WKPermissionDecision> completionHandler)
    {
        completionHandler(Browser.extensionPermission(queryPermission, origin: forOrigin, @in: webView));
    }
}

internal record struct SidePanelView(double head = 0) : View
{
    public Browser browser;
}

private struct SiteLine : View
{
    public Browser browser;

    private Seen seen;

    public SiteLine(Browser browser, SitePanelDelegate @delegate)
    {
        this.browser = browser;
        _seen = new StateObject(wrappedValue: new Seen(@delegate));
    }

    public sealed class Seen : ObservableObject
    {
        public string host = "";

        private AnyCancellable? watch;
    }
}

private record struct PanelPage(WKWebView? web) : NSViewRepresentable
{
    public WKWebView? web { get; init; } = web;
    public NSView makeNSView(Context context)
    {
        var holder = new NSView();
        place(@in: holder);
        return holder;
    }

    public void updateNSView(NSView holder, Context context)
    {
        place(@in: holder);
    }
}

internal record struct SidePanelBeside(bool onLeft, bool card, double width, double head = 0) : View
{
    public bool onLeft { get; init; } = onLeft;
    public bool card { get; init; } = card;
    public double width { get; init; } = width;
    public Browser browser;

    public Preferences prefs;

    private double? start;

    private double? live;

    private bool over = false;
}

internal struct SidePanelToolbar : View
{
    public Browser browser;

    private Nav nav;

    public readonly double height;

    private string typed = "";

    private bool typing;

    public SidePanelToolbar(Browser browser, WKWebView? web, double height)
    {
        this.browser = browser;
        this.height = height;
        _nav = new StateObject(wrappedValue: new Nav(web));
    }

    public sealed class Nav : ObservableObject
    {
        public readonly WKWebView? web;

        public bool back = false;

        public bool forward = false;

        public bool loading = false;

        public Uri? url;
    }

    public static readonly Text.TruncationMode restTruncation = Text.TruncationMode.head;

    private string shown
    {
        get
        {
            return SiteLine.Seen.name(nav.url);
        }
    }

    public static string editable(Uri? arrived)
    {
        return (arrived?.absoluteString ?? "");
    }
}
