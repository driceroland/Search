// Generated from Sources/Search/Tab.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Web
{
    public static readonly string userAgentName = $"Version/{(safariVersion)} Safari/605.1.15";

    public static readonly WKProcessPool pool = () => { var pool = new WKProcessPool(); SiteLocation.provide(pool); return pool; }();

    public static void close(WKWebView web)
    {
        var close = new NSSelectorFromString("_close");
        if (web.responds(to: close))
        {
            web.perform(close);
        }
    }

    public static readonly TimeInterval heldGrace = 2;

    public static Func<WKWebView, bool>? responsiveInTest;

    public static void backspaceStays(WKPreferences preferences)
    {
        backspace(preferences, goesBack: Store.settings.@bool(forKey: Preferences.backspaceKey));
    }

    public static void backspaceEverywhere()
    {
        foreach (var page in pages.allObjects)
        {
            backspaceStays(page.configuration.preferences);
        }
    }

    public static void tabLinks(WKPreferences preferences)
    {
        preferences.tabFocusesLinks = Store.settings.@bool(forKey: Preferences.tabLinksKey);
    }

    public static void tabLinksEverywhere()
    {
        foreach (var page in pages.allObjects)
        {
            tabLinks(page.configuration.preferences);
        }
    }
}

internal static class Autoplay
{
    private static string key(string host)
    {
        return ("autoplay." + host);
    }

    public static bool allowed(string host)
    {
        return Store.settings.@bool(forKey: key(host));
    }

    public static void set(bool on, string @for)
    {
        if (on)
        {
            Store.settings.set(true, forKey: key(@for));
        }
        else
        {
            Store.settings.removeObject(forKey: key(@for));
        }
    }
}

internal sealed class Reading : ObservableObject
{
    public double value = 0;
}

internal sealed class Navigation : ObservableObject
{
    public bool loading = false;

    public bool canGoBack = false;

    public bool canGoForward = false;
}

internal sealed class Pulling : ObservableObject
{
    public Pull? pull;
}

internal record struct ReadingFill(double width) : View
{
    public double width { get; init; } = width;
    public Reading meter;
}

internal sealed class Tab : ObservableObject, Identifiable, HandsKeysBack
{
    public PageView web
    {
        get
        {
            if ((built is { } __swiftOptional4))
            {
                return __swiftOptional4;
            }
            var view = build();
            built = view;
            return view;
        }
    }

    public PageView? built;

    public WKUserContentController? contentController;

    private WKWebViewConfiguration? made;

    public (Uri url, DateTimeOffset at, WKNavigation? navigation)? typedAddress;

    public Uri? httpsGuess;

    public bool carriesExtensions
    {
        get
        {
            return (configuration.webExtensionController != null);
        }
    }

    public WKWebsiteDataStore store;

    private NSObject? pageDelegate;

    private string veils = "";

    public List<Veil> passingVeils = new List<Veil> {  };

    public string passingCSS
    {
        get
        {
            return passingVeils.map((__swiftArg6_0) => ("\n" + __swiftArg6_0.rule)).joined();
        }
    }

    public string title = "";

    public Uri? address;

    public PullRequestStatus? pullRequestStatus;

    private Guid? pullRequestRead;

    private AnyCancellable? pullRequestPreference;

    public void clearPullRequestStatus()
    {
        if ((pullRequestRead != null))
        {
            pullRequestRead = null;
            built?.evaluateInSearch("window.__searchCancelPRRead?.()");
        }
        if ((pullRequestStatus != null))
        {
            pullRequestStatus = null;
        }
    }

    public Uri? committed;

    public PrintSheet.Cancellations? printCancellations;

    public bool painted = false;

    public Uri? pageAddress
    {
        get
        {
            return (committed ?? address);
        }
    }

    public Uri? restAddress
    {
        get
        {
            if ((failure != null) && (failedAt is { } __swiftOptional7))
            {
                return __swiftOptional7;
            }
            return ((built == null) ? address : committed);
        }
    }

    public Uri? failedAt;

    public ulong documentGeneration = 0;

    public Uri? held;

    private Uri? heldOver;

    public void hold(Uri url)
    {
        held = url;
        heldOver = built?.backForwardList.currentItem?.url;
        address = url;
        failure = null;
    }

    public string? failure;

    private bool dnsRetryMade = false;

    public double? screens;

    public bool reader = false;

    private bool seekingTwin = false;

    public NSImage? icon;

    public NSColor? pageColor;

    public (string site, string page, NSImage image)? liveIcon;

    public bool typing = false;

    public bool immersed = false;

    public bool floating = false;

    public bool inPictureInPicture = false;

    private DispatchWorkItem? pictureInPictureGrace;

    private bool pausedOcclusion = false;

    public bool onCall = false;

    private CallWatch? callWatch;

    public record struct Capture(WKMediaCaptureState camera, WKMediaCaptureState microphone)
    {
    }

    private bool cameraPaused = false;

    private bool microphonePaused = false;

    private List<(Action again, Action drop)> waiting = new List<(Action again, Action drop)> {  };

    public bool holdWhilePaused(Action again, Action drop)
    {
        if (!((cameraPaused || microphonePaused)))
        {
            return false;
        }
        waiting.append((again, drop));
        showCapture();
        return true;
    }

    private void showCapture()
    {
        if (!((built is { } __swiftOptional11)))
        {
            return;
        }
        var held = keepPaused(__swiftOptional11);
        if ((capture != held))
        {
            capture = held;
        }
    }

    public Action? leave;

    public double zoom = 1;

    public Action<Tab, double>? onZoom;

    public Action<Tab, string?>? onLink;

    public Action<Tab>? onKeys;

    public bool noisy = false;

    public DateTimeOffset? lastHeard;

    public bool playingVideo = false;

    public bool stilled = false;

    private bool suspended = false;

    public bool dusked = false;

    public bool? duskNative;

    public List<WKFrameInfo> duskFrames = new List<WKFrameInfo> {  };

    public bool muted = false;

    public bool recording = false;

    public bool agentWorking = false;

    public void toggleMute()
    {
        muted.toggle();
        if ((built is { } __swiftOptional14))
        {
            Muter.set(muted, on: __swiftOptional14);
        }
    }

    public Action<Tab, Veil>? onPick;

    public Action<Tab, Veil>? onShape;

    public Action<Tab>? onSignIn;

    public Action<Tab, CGRect?, bool, bool, bool, bool, Fill?>? onField;

    public string fieldTyped = "";

    public string? codeFieldID;

    public Action<Tab, WKFrameInfo, string?>? onCodeFocus;

    public Action<Tab, Login, string?, bool, bool>? onCredentials;

    public Action<Tab>? onPickEnd;

    public Action<Tab, string>? onPickTrouble;

    public Action<Tab, Uri>? onImageMenu;

    public Action<Tab, Uri, bool>? onImageItem;

    public Func<Tab, Uri, List<NSMenuItem>>? onPictureItems;

    public WKFrameInfo? imageFrame
    {
        get
        {
            return images.frame;
        }
    }

    public Func<string?>? searchName;

    public Action<Tab, string>? onSearch;

    public Action<Tab, Uri>? onGoTo;

    public Action<Tab, Uri, bool>? onOpenHistory;

    public Action<Tab>? onBookmark;

    public Func<Tab, string?>? groundTitle;

    public Action<Tab>? onGround;

    public Func<Tab, bool>? isKept;

    public Action<Tab>? onStoreAdd;

    public enum LinkClick
    {
        middle,
        command,
        shiftCommand,
    }

    public Action<Tab, Uri, LinkClick>? onLinkClick;

    public Action<Tab, Uri, bool>? onFileLink;

    public Action<Tab, Uri>? onCross;

    public string? storePlaced;

    public List<WKFrameInfo> mediaFrames
    {
        get
        {
            return media.frames;
        }
    }

    private Timer? quiet;

    public bool hushing
    {
        get
        {
            return (quiet != null);
        }
    }

    public bool meetPiPArmed = false;

    public (TimeInterval at, double width, double height)? meetPiPAsk;

    public TimeInterval? meetPiPAuto;

    public List<BlockedPopup> blockedPopups = new List<BlockedPopup> {  };

    public Dictionary<string, HashSet<string>> appSites = new Dictionary<string, HashSet<string>> {  };

    public TranslationMark? translation;

    public PageTranslator? translator;

    public List<WKFrameInfo> translateFrames = new List<WKFrameInfo> {  };

    public (Uri url, string to)? translateOnWake;

    public bool pacing = false;

    public string? awakeHost
    {
        get
        {
            if (!((address is { } __swiftOptional15) && new[] { "http", "https" }.contains(__swiftOptional15.scheme?.lowercased())))
            {
                return null;
            }
            return __swiftOptional15.host()?.lowercased();
        }
    }

    public readonly bool shy;

    public AppleFill? appleFill;

    public readonly bool bench;

    public bool agent = false;

    public Tab.ID? opener;

    public bool popup = false;

    public string? pin;

    public bool extensionPinned = false;

    public static ulong membership = 0;

    public Uri? home;

    public Guid? pinID;

    public string? pinTitle;

    public bool everywhere = false;

    public (string site, DateTimeOffset at)? peeked;

    public bool listed = false;

    public Guid? pinFolder;

    public Guid? twinID;

    public Guid? groupID;

    public string? name;

    public record struct Tidied(string of, string text, bool quiet)
    {
        public string of { get; init; } = of;
        public string text { get; init; } = text;
        public bool quiet { get; init; } = quiet;
    }

    public Tidied? tidy;

    public string? worn
    {
        get
        {
            if (!((tidy is { } __swiftOptional16) && Shared.prefs.tidiesTitles && (__swiftOptional16.of == TidyTitles.plain(title))))
            {
                return null;
            }
            return __swiftOptional16.text;
        }
    }

    public string? glint
    {
        get
        {
            return ((tidy?.quiet == true) ? null : worn);
        }
    }

    public bool looked = false;

    public DateTimeOffset? letGo;

    public string draft = "";

    public bool leftByLastClose = false;

    public bool isFloatingPlaceholder
    {
        get
        {
            return (((((((((leftByLastClose && Shared.prefs.floatingNewTab) && isBlank) && (pending == null)) && draft.isEmpty) && (pin == null)) && (groupID == null)) && (name == null)) && (!shy)) && (!bench));
        }
    }

    public Uri? pending;

    public bool restored = false;

    public bool tucked = false;

    public bool keptInView
    {
        get
        {
            return Tab.keptInView(asleep: asleep, restored: restored, tucked: tucked);
        }
    }

    public bool looksAsleep
    {
        get
        {
            return Tab.looksAsleep(asleep: asleep, pinned: (pin != null), restored: restored, dimsWaitingPins: Shared.prefs.dimsWaitingPins);
        }
    }

    private Any? memory;

    public Any? keepsake
    {
        get
        {
            if (!((built is { } __swiftOptional17)))
            {
                return memory;
            }
            return (__swiftOptional17.isLoading ? null : __swiftOptional17.interactionState);
        }
    }

    private KeptPicture? picture;

    public string? sleepingSession;

    public string? sleepingPlace;

    public bool hasKeptPicture
    {
        get
        {
            return (picture != null);
        }
    }

    public Data? keptPicture
    {
        get
        {
            return picture?.bytes;
        }
    }

    public NSImage? cover;

    public bool away = false;

    private List<NSKeyValueObservation> watch = new List<NSKeyValueObservation> {  };

    private bool needsTopColor = true;

    private long colorRequest = 0;

    private void takeColor()
    {
        needsTopColor = true;
        refreshPageColor();
    }

    public bool isBlank
    {
        get
        {
            return ((address == null) && (page == null));
        }
    }

    public bool isWeb
    {
        get
        {
            return ((address != null) && (!showsMarkdown));
        }
    }

    public MarkdownDocument? markdown;

    public HTTPURLResponse? remoteMarkdownResponse;

    public bool showsMarkdown = false;

    public MarkdownEditor? markdownEditor;

    private List<Uri> markdownBack = new List<Uri> {  };

    private List<Uri> markdownForward = new List<Uri> {  };

    public void takeMarkdown(MarkdownDocument document, MarkdownEditor? editor)
    {
        showsMarkdown = true;
        markdown = document;
        markdownEditor = editor;
        address = document.url;
        title = document.url.lastPathComponent;
    }

    public InternalPage? page;

    private List<InternalPage> trail = new List<InternalPage> {  };

    private List<InternalPage> ahead = new List<InternalPage> {  };

    private InternalPage? behind;

    public Uri? shownURL
    {
        get
        {
            return (page?.url ?? address);
        }
    }

    private void steps()
    {
        var webBack = ((built?.canGoBack == true) || (!markdownBack.isEmpty));
        var back = ((page != null) ? (!trail.isEmpty) : ((webBack || (behind != null)) || (((failedAt != null) && (committed != null)))));
        var forward = ((page != null) ? (!ahead.isEmpty) : (((built?.canGoForward ?? false)) || (!markdownForward.isEmpty)));
        if ((canGoBack != back))
        {
            canGoBack = back;
        }
        if ((canGoForward != forward))
        {
            canGoForward = forward;
        }
    }

    public Tab(bool shy = false, bool bench = false, WKWebViewConfiguration? configuration = null)
    {
        this.shy = shy;
        this.bench = bench;
        var configuration = (configuration ?? Web.configuration(shy: shy));
        made = configuration;
        store = configuration.websiteDataStore;
        if (Store.testing)
        {
            Tab.live.add(this);
        }
    }

    public Tab(Guid space)
    {
        shy = false;
        bench = false;
        store = Spaces.store(@for: space);
        if (Store.testing)
        {
            Tab.live.add(this);
        }
    }

    public Tab(void drawing)
    {
        shy = false;
        bench = false;
        store = Tab.drawingStore;
        if (Store.testing)
        {
            Tab.live.add(this);
        }
    }

    public void magnify(double to)
    {
        if ((page != null))
        {
            magnifyOwn(to: to);
            return;
        }
        var pdf = showsPDF;
        var wanted = (pdf ? Math.Min(Tab.pdfZooms.upperBound, Math.Max(Tab.pdfZooms.lowerBound, to)) : Math.Min(3, Math.Max(0.4, to)));
        if (!((Math.Abs((wanted - web.pageZoom)) > 0.004)))
        {
            return;
        }
        web.stopSmartZoom();
        web.pageZoom = wanted;
        zoom = wanted;
        if ((!pdf))
        {
            rememberZoom();
        }
        onZoom(this, wanted);
    }

    public void magnify(double by)
    {
        if ((page != null))
        {
            magnifyOwn(to: (zoom * by));
            return;
        }
        magnify(to: (web.pageZoom * by));
    }

    public void resetZoom()
    {
        if ((page != null))
        {
            magnifyOwn(to: 1);
            return;
        }
        web.stopSmartZoom();
        magnify(to: (showsPDF ? 1 : Tab.defaultZoom));
        if (!((web.magnification != 1)))
        {
            return;
        }
        web.magnification = 1;
        onZoom(this, 1);
    }

    private void magnifyOwn(double to)
    {
        var wanted = Math.Min(3, Math.Max(0.4, to));
        if (!((Math.Abs((wanted - zoom)) > 0.004)))
        {
            return;
        }
        zoom = wanted;
        onZoom(this, wanted);
    }

    public void rearm()
    {
        arm(hiding: veils);
    }

    public void applyVeils(string css)
    {
        built?.evaluateInSearch(Veiling.style(css));
    }

    public void startPicking(bool shaping = false)
    {
        web.evaluateInSearch($"window.__officeVeil && window.__officeVeil.on({(shaping)})");
    }

    public void stopPicking()
    {
        web.evaluateInSearch("window.__officeVeil && window.__officeVeil.off()");
    }

    public void foundSignIn()
    {
        onSignIn(this);
    }

    public string? fieldFrameHost;

    public WKFrameInfo? fieldFrame;

    public bool cardFrameFocused = false;

    private List<WKFrameInfo> cardFrames = new List<WKFrameInfo> {  };

    public Action<Tab, string, Dictionary<string, string>>? onCardSent;

    public void cardFrameLeft()
    {
        cardFrameFocused = false;
    }

    public bool signInFrameFocused = false;

    private long signInFrameToken = 0;

    private (WKFrameInfo frame, CGRect rect, bool passwords, bool name, bool wide, bool code, string typed)? signInFrameState;

    public void signInFrameLeft()
    {
        signInFrameFocused = false;
        signInFrameState = null;
    }

    private record struct SignInName(string site, string user, string? origin)
    {
        public string site { get; init; } = site;
        public string user { get; init; } = user;
        public string? origin { get; init; } = origin;
    }

    private SignInName? named;

    private record struct SentSignIn(Login login, string? appleOrigin, bool updateOnly, bool asksName = false)
    {
        public Login login { get; init; } = login;
        public string? appleOrigin { get; init; } = appleOrigin;
        public bool updateOnly { get; init; } = updateOnly;
    }

    private SentSignIn? sent;

    public void formSent()
    {
        built?.evaluateInSearch("window.__officeForms && window.__officeForms.sent && window.__officeForms.sent()");
    }

    public void picked(Veil veil)
    {
        onPick(this, veil);
    }

    public void shaped(Veil veil)
    {
        onShape(this, veil);
    }

    public void peek(string selector, string keeping)
    {
        web.evaluateInSearch($"window.__officeVeil && window.__officeVeil.peek(`{(escape(keeping))}`, `{(escape(selector))}`)");
    }

    public void unpeek(string css)
    {
        web.evaluateInSearch($"window.__officeVeil && window.__officeVeil.unpeek(`{(escape(css))}`)");
    }

    public void pickingEnded()
    {
        onPickEnd(this);
    }

    public void pickingFailed(string reason)
    {
        onPickTrouble(this, reason);
    }

    public void scrolled(double to, double of, double? screens = null)
    {
        if ((screens is { } __swiftOptional39))
        {
            measured(screens: __swiftOptional39);
        }
        var fraction = ((of > 0) ? (((Math.Min(1, Math.Max(0, (to / of))) * 100)).rounded() / 100) : 0);
        if ((fraction != reading))
        {
            reading = fraction;
        }
    }

    public void measured(double screens)
    {
        this.screens = (((Math.Max(1, screens) * 10)).rounded() / 10);
    }

    public void go(Uri to)
    {
        navigate(to: to, recording: true);
    }

    private ulong? waitingForExternal;

    public bool asleep
    {
        get
        {
            return (pending != null);
        }
    }

    public Uri? putAwayAt;

    private Guid? sleepConfirmation;

    public bool showsSleepMoon
    {
        get
        {
            return (sleepConfirmation != null);
        }
    }

    public void playbackChanged()
    {
        made?.mediaTypesRequiringUserActionForPlayback = Web.playback;
    }

    public void unsaved(Action<bool> done)
    {
        if ((markdown is { } __swiftOptional41))
        {
            done(__swiftOptional41.isDirty);
        }
        else
        {
            PageDrafts.unsaved(@in: built, done);
        }
    }

    public void cover(NSImage with)
    {
        cover = with;
    }

    public bool stale = false;

    private bool dead = false;

    public bool recoverFromCrash(PageEnd end = PageEnd.unknown, DateTimeOffset at = DateTimeOffset.UtcNow)
    {
        if (!((address is { } __swiftOptional45)))
        {
            return false;
        }
        if (!(crashes.another(at: at)))
        {
            failure = end.message;
            dead = true;
            return false;
        }
        failure = null;
        loadAndVerify(__swiftOptional45);
        return true;
    }

    private ulong loadGeneration = 0;

    public void setAddressOptimistically(Uri url)
    {
        address = url;
        failure = null;
        adoptIcon();
    }

    public void forget()
    {
        address = null;
        icon = null;
    }

    public void touch(DateTimeOffset at = DateTimeOffset.UtcNow, bool looked = true)
    {
        touched = at;
        if (looked)
        {
            this.looked = true;
        }
    }

    public Uri? stepURL(bool back)
    {
        if (!((page == null)))
        {
            return null;
        }
        if (back && (failedAt != null) && (failure != null) && (committed is { } __swiftOptional58))
        {
            return __swiftOptional58;
        }
        return (back ? (built?.backForwardList.backItem?.url ?? markdownBack.last) : (built?.backForwardList.forwardItem?.url ?? markdownForward.last));
    }

    public void leaving()
    {
        quiet?.invalidate();
        quiet = null;
        media.forget();
        handPause();
    }

    private void hush()
    {
        quiet = null;
        if ((!noisy))
        {
            fullPace(false);
        }
        if (!((!noisy) && (!floating) && (!inPictureInPicture) && (built != null)))
        {
            return;
        }
        if (!(MediaKeysKeeper.shared.handsBack(this)))
        {
            return;
        }
        handBack();
    }
}

internal sealed class AudioWatch : NSObject
{
    private static readonly string key = "_isPlayingAudio";

    private Action<bool>? tell;

    public void stop()
    {
        if (!((web is { } __swiftOptional67) && (tell != null)))
        {
            return;
        }
        __swiftOptional67.removeObserver(this, forKeyPath: AudioWatch.key);
        tell = null;
        this.web = null;
    }
}

internal sealed class MiddleRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeMiddle";

    public static readonly string watch = "(function () {\n  if (window.__officeMiddle) return;\n  window.__officeMiddle = true;\n  // Heard on the way down, before the page's own handlers, since some\n  // stop the event there — YouTube's links did, and a middle-click on\n  // them opened nothing, only some of the time. Whether the page wanted\n  // the click for itself is asked once they have all run: a page that\n  // prevented it keeps it, as in Chrome.\n  // The link is found now: once the event is over its path is empty.\n  window.addEventListener('auxclick', function (e) {\n    if (e.button !== 1 || !e.isTrusted) return;\n    var href = link(e);\n    if (!href) return;\n    setTimeout(function () {\n      if (!e.defaultPrevented) window.webkit.messageHandlers.officeMiddle.postMessage({ href: href });\n    }, 0);\n  }, true);\n  // ⌘-click on a link: a tab of its own, whatever the page does with\n  // the click. Some shops (Zara Home's grid, for one) take every click\n  // on a product for their own router and never look at ⌘, so the page\n  // went where you were. Taken here, on the way down, before them —\n  // only a link to the web that leaves this page: a link to \"#\" is a\n  // button in disguise, and keeps doing what the page makes it do.\n  // ⇧ as well brings the new tab to the front, as in every browser.\n  window.addEventListener('click', function (e) {\n    if (e.button !== 0 || !e.isTrusted || !e.metaKey || e.ctrlKey || e.altKey) return;\n    var a = anchor(e);\n    if (!a || a.hasAttribute('download')) return;\n    var href = link(e);\n    if (!/^https?:/i.test(href)) return;\n    if (href.split('#')[0] === location.href.split('#')[0]) return;\n    e.preventDefault();\n    e.stopImmediatePropagation();\n    window.webkit.messageHandlers.officeMiddle.postMessage({ href: href, front: e.shiftKey });\n  }, true);\n  // A page on this Mac linking to another file. WebKit lets a file page\n  // read only its own folder, and drops a click on a link out of it\n  // before Search is asked: the page stayed where it was, and only the\n  // address typed in opened it. Search opens it the way it opens a typed\n  // one. A plain click the page hasn't claimed, to a file, not a jump\n  // within the page and not a download.\n  if (location.protocol === 'file:') window.addEventListener('click', function (e) {\n    if (e.button !== 0 || !e.isTrusted || e.defaultPrevented) return;\n    if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;\n    var a = anchor(e);\n    if (!a || a.hasAttribute('download')) return;\n    var target = (a.getAttribute('target') || '').toLowerCase();\n    if (['', '_self', '_top', '_parent', '_blank'].indexOf(target) < 0) return;\n    var href = a.href;\n    if (typeof href !== 'string' || href.indexOf('file:') !== 0) return;\n    if (href.split('#')[0] === location.href.split('#')[0]) return;\n    e.preventDefault();\n    window.webkit.messageHandlers.officeMiddle.postMessage({ file: href, blank: target === '_blank' });\n  }, false);\n  function anchor(e) {\n    var path = e.composedPath();\n    for (var i = 0; i < path.length; i++) {\n      var tag = path[i].tagName ? path[i].tagName.toLowerCase() : '';\n      if (tag === 'a' || tag === 'area') return path[i];\n    }\n    return null;\n  }\n  function link(e) {\n    // The path, not the parents: a link inside an open shadow root is\n    // on it too. An <area> of an image map is a link, and so is an SVG\n    // <a>, whose href is an object that holds the address as written.\n    var path = e.composedPath();\n    for (var i = 0; i < path.length; i++) {\n      var el = path[i];\n      var tag = el.tagName ? el.tagName.toLowerCase() : '';\n      if (tag !== 'a' && tag !== 'area') continue;\n      var href = el.href;\n      if (href && typeof href === 'object') {\n        try { href = href.baseVal ? new URL(href.baseVal, el.baseURI).href : ''; } catch (_) { href = ''; }\n      }\n      if (!href) continue;\n      return href;\n    }\n    return '';\n  }\n})();";
}

internal sealed class PageView : WKWebView, NSTextContent
{
    private NSTextContentType? requestedContentType;

    private Func<bool>? currentCodeFocus;

    private MessageCodeTarget? codeTarget;

    private WKFrameInfo? codeFrame;

    private Task<void, Never>? codeCheck;

    public List<WKFrameInfo> draftFrames = new List<WKFrameInfo> {  };

    private bool inRoom = false;

    public bool inPictureInPicture = false;

    public Action? onMenuClosed;

    private double peekSpread = 0;

    private bool peekArmed = false;

    public static readonly double peekOpens = 0.3;

    private void translatePage(NSMenuItem item)
    {
        onTranslate();
    }

    public Func<bool>? translating;

    public Action? onTranslate;

    public static string? picking;

    public static List<string> lastMenu = new List<string> {  };

    public Func<string?>? searchName;

    public Action<string>? onSearch;

    private string? selection;

    public Action<Uri>? onGoTo;

    private (string text, DateTimeOffset at)? selected;

    public void keepSelection(string text)
    {
        selected = (text, DateTimeOffset.UtcNow);
    }

    public Func<bool>? bookmarked;

    public Action? onBookmark;

    private void bookmarkPage(NSMenuItem item)
    {
        onBookmark();
    }

    public Func<string?>? groundTitle;

    public Action? onGround;

    private void groundSite(NSMenuItem item)
    {
        onGround();
    }

    public static readonly string selected = "(function read(doc) {\n  var el = doc.activeElement;\n  if (el && /^(IFRAME|FRAME)$/.test(el.tagName)) {\n    try { return el.contentDocument ? read(el.contentDocument) : ''; } catch (e) { return ''; }\n  }\n  if (el && (el.tagName === 'TEXTAREA' || (el.tagName === 'INPUT' && el.type !== 'password'))) {\n    try {\n      var from = el.selectionStart, to = el.selectionEnd;\n      if (typeof from === 'number' && typeof to === 'number' && to > from) return el.value.slice(from, to);\n    } catch (e) {}\n  }\n  if (el && el.tagName === 'INPUT' && el.type === 'password') return '';\n  var s = doc.getSelection();\n  return s ? s.toString() : '';\n})(document)";

    private (AnyObject? target, Selector? action) webSearch = (null, null);

    private (AnyObject? target, Selector? action) inspectItem = (null, null);

    private NSPoint? inspectPoint;

    private (AnyObject? target, Selector? action) openLink = (null, null);

    public (Uri url, DateTimeOffset at)? menuLink;

    private DateTimeOffset? behindSince;

    public bool takeBehind()
    {
        try
        {
            return (behindSince.map((__swiftArg74_0) => (DateTimeOffset.UtcNow.timeIntervalSince(__swiftArg74_0) < 1)) ?? false);
        }
        finally
        {
            behindSince = null;
        }
    }

    private (AnyObject? target, Selector? action) copyLink = (null, null);

    public (Uri? url, bool keep, DateTimeOffset at)? picture;

    public void keepPicture(Uri? url, bool keep)
    {
        picture = (((url == null) && (!keep)) ? null : (url, keep, DateTimeOffset.UtcNow));
    }

    public Func<Uri, List<NSMenuItem>>? pictureItems;

    public Action<Uri, bool>? onImage;

    private DateTimeOffset? besideSince;

    public bool takeBeside()
    {
        try
        {
            return (besideSince.map((__swiftArg80_0) => (DateTimeOffset.UtcNow.timeIntervalSince(__swiftArg80_0) < 1)) ?? false);
        }
        finally
        {
            besideSince = null;
        }
    }

    private DateTimeOffset? privateSince;

    public bool takePrivate()
    {
        try
        {
            return (privateSince.map((__swiftArg82_0) => (DateTimeOffset.UtcNow.timeIntervalSince(__swiftArg82_0) < 1)) ?? false);
        }
        finally
        {
            privateSince = null;
        }
    }

    public Action<Pull?>? onPull;

    public Action<Uri, bool>? onOpenStep;

    public Action? leave;

    public Action? onTouch;

    public Action<double>? onWheelZoom;

    public Action? onAttached;

    public Action? onFirstFrame;

    public Action? onKeys;

    public bool usesInWindowFullScreen = false;

    public bool leavesInWindowFullScreenOnEntry = false;

    public static bool handedAsClick = false;

    public bool covered = false;

    public bool hears(NSEvent @event)
    {
        return (!underCover)(@event);
    }

    private List<PointerGate> gates = new List<PointerGate> {  };

    public void inTurn(LoadTurns.Load load)
    {
        LoadTurns.shared.start(this, load);
    }

    private bool seenScaled
    {
        get
        {
            var seen = convert(bounds, to: null).size;
            return ((Math.Abs((seen.width - bounds.width)) > 0.01) || (Math.Abs((seen.height - bounds.height)) > 0.01));
        }
    }

    private Action? onWindow;

    private ulong waits = 0;

    private ModernKeys.Mode? navigationMode = ModernKeys.Mode.off;

    public long navigationRevision = 0;

    private List<NSEvent> handed = new List<NSEvent> {  };

    public static long quieted = 0;

    private enum FirstFrame
    {
        shown,
        held,
        looking,
        presenting,
    }

    public static readonly TimeInterval fadeIn = 0.12;

    public static readonly ulong firstFrame = (1 << 1);

    private enum Axis
    {
        across,
        down,
    }

    private double sideways = 0;

    private double gatheredX = 0;

    private double gatheredY = 0;

    private Axis? axis;

    private bool back = true;

    private bool? free;

    private bool answered = false;

    private CGPoint? swipePoint;

    private DateTimeOffset? asked;

    private bool spent = false;

    private bool refused = false;

    private DateTimeOffset? lastTaken;

    private DateTimeOffset? scrolledDown;

    private bool afterScroll = false;

    private double peak = 0;

    private bool armedNow = false;

    private bool listening = false;

    private bool showing = false;

    private bool going = false;

    private bool swipeNewTab = false;

    private bool went = false;

    public bool startsNewPage = false;

    public WKNavigation? pendingPage;

    private bool canStopForBack
    {
        get
        {
            return (((pendingPage != null) && isLoading) && (backForwardList.currentItem != null));
        }
    }

    private bool canSwipeBack
    {
        get
        {
            return ((canGoBack || (leave != null)) || canStopForBack);
        }
    }

    private long pulls = 0;

    private DispatchWorkItem? holding;

    private List<Stop>? stops;

    private List<WKBackForwardListItem> items = new List<WKBackForwardListItem> {  };

    private long picked = 0;

    private double climbed = 0;

    public static bool holdsHistory = false;

    public static bool swipeTaps = true;

    private static readonly TimeInterval hold = 0.45;

    private static readonly double step = 22;

    private static readonly double arm = 70;

    private static readonly double flick = 30;

    private static readonly TimeInterval flickTime = 0.25;

    private static readonly double giveBack = 20;

    private static readonly TimeInterval scrollingOn = 0.4;

    private static readonly double plainlySideways = 3;

    private static readonly double show = 6;

    private Task<void, Never>? zoomTask;

    public void stopSmartZoom()
    {
        if (!((zoomTask != null)))
        {
            return;
        }
        zoomTask?.cancel();
        zoomTask = null;
        zoomPicture?.removeFromSuperlayer();
        zoomPicture = null;
    }

    private record struct SmartZoom(double ox, double oy, double scale, double x, double y) : Decodable;

    private double axisRatio
    {
        get
        {
            return (afterScroll ? PageView.plainlySideways : 1.3);
        }
    }

    private bool leaves
    {
        get
        {
            return (((back && (!canGoBack)) && (leave != null)) && (!canStopForBack));
        }
    }

    private double travel
    {
        get
        {
            return Math.Max(0, (back ? sideways : (-sideways)));
        }
    }

    public Uri? swipeTargetURL(bool? back = null)
    {
        if ((stops != null) && items.indices.contains(picked))
        {
            return items[picked].url;
        }
        var goingBack = (back ?? back);
        return (goingBack ? backForwardList.backItem?.url : backForwardList.forwardItem?.url);
    }

    private static readonly string inside = "(function () {\n  var v = window.visualViewport, d = document.documentElement;\n  if (!v || !d) return true;\n  var wide = Math.max(d.scrollWidth, d.clientWidth);\n  return v.pageLeft > -0.5 && v.pageLeft + v.width < wide + 0.5;\n})()";
}

internal sealed class ScrollRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeScroll";

    private static string setReading(bool on)
    {
        return $"window.__officeScrollReading?.({(on)});";
    }
}

internal struct CrashCount
{
    public CrashCount() { }

    private List<DateTimeOffset> times = new List<DateTimeOffset> {  };

    public bool another(DateTimeOffset at = DateTimeOffset.UtcNow)
    {
        times = (times.filter((__swiftArg99_0) => (at.timeIntervalSince(__swiftArg99_0) < 60)) + new[] { at });
        return (times.count <= 2);
    }

    public bool gaveUp
    {
        get
        {
            return (times.count > 2);
        }
    }
}

internal enum PageEnd : long
{
    unknown = (-1),
    memory = 0,
    processor = 1,
    asked = 2,
    crash = 3,
}

internal static class Armed
{
    private record struct Place(ulong @file, ulong line, bool start, bool mainFrameOnly, ObjectIdentifier world)
    {
        public ulong @file { get; init; } = @file;
        public ulong line { get; init; } = line;
        public bool start { get; init; } = start;
        public bool mainFrameOnly { get; init; } = mainFrameOnly;
        public ObjectIdentifier world { get; init; } = world;
    }

    private static Dictionary<Place, (string source, WKUserScript script)> made = new Dictionary<Place, (string source, WKUserScript script)> {  };
}
