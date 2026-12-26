// Generated from Sources/Search/Browser.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Browser : NSObject, ObservableObject
{
    private static Dictionary<Guid, ImportFile.Control> activeFileImports = new Dictionary<Guid, ImportFile.Control> {  };

    private static bool fileImportTerminating = false;

    public static bool cancelAllFileImports()
    {
        fileImportTerminating = true;
        foreach (var control in activeFileImports.values)
        {
            control.cancel();
        }
        return (!activeFileImports.isEmpty);
    }

    public static bool hasActiveFileImports
    {
        get
        {
            return (!activeFileImports.isEmpty);
        }
    }

    public List<Tab> tabs = new List<Tab> {  };

    private Tab.ID? selectionAnchor;

    public List<TabSplit> splits = new List<TabSplit> {  };

    public List<TabGroup> tabGroups = new List<TabGroup> {  };

    public Guid? editingGroupID;

    public (Tab.ID? id, TimeInterval at)? cameFrom;

    public Tab.ID? activeID;

    public TabSplit? activeSplit
    {
        get
        {
            if (!(prefs.splitView && (activeID is { } __swiftOptional1)))
            {
                return null;
            }
            return splits.first((__swiftArg2_0) => __swiftArg2_0.contains(__swiftOptional1));
        }
    }

    public TabSplit? split(Tab @for)
    {
        if (!(prefs.splitView))
        {
            return null;
        }
        return splits.first((__swiftArg3_0) => __swiftArg3_0.contains(@for.id));
    }

    public bool standsInRow(Tab tab)
    {
        return (split(@for: tab).map((__swiftArg4_0) => (__swiftArg4_0.left == tab.id)) ?? true);
    }

    public HashSet<Tab.ID> hiddenRowIDs
    {
        get
        {
            var off = pairedOff;
            if ((active is { } __swiftOptional5) && __swiftOptional5.isFloatingPlaceholder && (!splits.contains)(where: (__swiftArg6_0) => __swiftArg6_0.contains(__swiftOptional5.id)))
            {
                off.insert(__swiftOptional5.id);
            }
            return off;
        }
    }

    public List<Tab> displayedTabs
    {
        get
        {
            var off = hiddenRowIDs;
            if (!((!off.isEmpty)))
            {
                return tabs;
            }
            return tabs.filter((__swiftArg7_0) => (!off.contains)(__swiftArg7_0.id));
        }
    }

    public bool allowsTabSwitcher
    {
        get
        {
            return (((((((((((((!welcoming) && (!reviewing)) && (styling == null)) && (!bookmarksOpen)) && (!veiling)) && (!summoning)) && (!makingSpace)) && (!peekInFront)) && (editingTab == null)) && (asking == null)) && (offering == null)) && (cardOffering == null)) && (suggestionShown == null));
        }
    }

    public Tab.ID? floating;

    public List<Tab.ID> sounding = new List<Tab.ID> {  };

    private List<Tab.ID> holdPlayers(Tab @for, Tab? otherwise)
    {
        var ids = new[] { @for.id, otherwise?.id }.compactMap((__swiftArg12_0) => __swiftArg12_0);
        foreach (var id in ids)
        {
            playerHolds.begin(id);
        }
        return ids;
    }

    private void releasePlayers(List<Tab.ID> ids)
    {
        if (ids.contains(where: sounding.contains))
        {
            playersWillChange();
        }
        foreach (var id in ids)
        {
            playerHolds.end(id);
        }
    }

    public bool welcoming = false;

    public bool newsShowing = false;

    public bool iphoneAsking = false;

    public readonly Bookmarks bookmarks;

    public bool bookmarksOpen = false;

    public Bookmark.ID? bookmarkCard;

    public void giveFieldTheKeys()
    {
        focusRequest += 1;
    }

    public bool tilesHaveFocus = false;

    public bool pageKept
    {
        get
        {
            return (active?.address.map(bookmarks.contains) ?? false);
        }
    }

    public bool canBookmarkAllTabs
    {
        get
        {
            return tabs.contains((__swiftArg14_0) => ((__swiftArg14_0.isWeb && (!__swiftArg14_0.shy)) && (!__swiftArg14_0.bench)));
        }
    }

    public void toggleBookmarks()
    {
        if ((!bookmarksOpen))
        {
            bookmarkCard = null;
        }
        bookmarksOpen.toggle();
    }

    public void openBookmarksTab()
    {
        bookmarksOpen = false;
        bookmarkCard = null;
        bookmarking = true;
    }

    public record struct FileImportJob(Guid id, string filename, string message, long completed = 0, long? total = null, bool cancelling = false)
    {
        public Guid id { get; init; } = id;
        public string filename { get; init; } = filename;
    }

    public FileImportJob? fileImport;

    private ImportFile.Control? fileImportControl;

    public void cancelFileImport()
    {
        if (!((fileImport != null)))
        {
            return;
        }
        fileImport?.cancelling = true;
        fileImport?.message = "Cancelling…";
        fileImportControl?.cancel();
    }

    public bool bringingExtensions = false;

    public void toggleSidebar()
    {
        withAnimation(Motion.glide, () => prefs.sidebar.toggle());
    }

    public Uri? searchURL(string @for)
    {
        return Engine.url(@for: @for, template: prefs.engine.template(custom: prefs.customEngine));
    }

    public bool folded = false;

    public bool pinless = false;

    public bool peeking = false;

    public bool floatingSidebarHeld = false;

    public TimeInterval columnGoneAt = 0;

    public bool foldingAway = false;

    public bool leavingOnGlass = false;

    public long leaveTicket = 0;

    public bool columnTurning = false;

    public long turnTicket = 0;

    public long foldTicket = 0;

    public bool fadeHeld = false;

    public long fadeTicket = 0;

    public bool editing = false;

    public bool editingPeek = false;

    public bool launching = false;

    private Guid? launchGroup;

    private record struct LinkRun(Tab.ID opener, Tab.ID last)
    {
        public Tab.ID opener { get; init; } = opener;
        public Tab.ID last { get; init; } = last;
    }

    private LinkRun? linkRun;

    private (Tab.ID tab, LinkRun run)? runBeforeScript;

    public SearchSite? siteChip;

    public History history
    {
        get
        {
            return Spaces.history(@for: spaceID);
        }
    }

    public long refusals = 0;

    public long focusRequest = 0;

    private CFTimeInterval? focusAsked;

    private List<NSEvent> heldKeys = new List<NSEvent> {  };

    public bool summoning = false;

    public bool cycling = false;

    public Tab? active
    {
        get
        {
            if ((activeHit is { } __swiftOptional22) && (__swiftOptional22.id == activeID))
            {
                return __swiftOptional22;
            }
            var found = tabs.first((__swiftArg23_0) => (__swiftArg23_0.id == activeID));
            activeHit = found;
            return found;
        }
    }

    private Tab? activeHit;

    public bool fieldShowing
    {
        get
        {
            return (editing || (active?.isBlank ?? true));
        }
    }

    public bool fieldOnWindow
    {
        get
        {
            return ((((prefs.fieldOnWindow && editing) && (!editingInline)) && active.map)((__swiftArg24_0) => (!__swiftArg24_0.isBlank)) ?? false);
        }
    }

    public bool fieldOverPeek
    {
        get
        {
            return ((((editing && (!editingInline)) && peekInFront) && active.map)((__swiftArg26_0) => (!__swiftArg26_0.isBlank)) ?? false);
        }
    }

    public bool inlineEdit = false;

    public bool editingInline
    {
        get
        {
            return (editing && inlineEdit);
        }
    }

    public enum FieldMode
    {
        blank,
        newTab,
        thisTab,
        switcher,
    }

    public string completed
    {
        get
        {
            if ((picked is { } __swiftOptional27) && offers.indices.contains(__swiftOptional27) && (!typing.pickedByTyping))
            {
                return offers[__swiftOptional27].key;
            }
            return (typed + ((ending ?? "")));
        }
    }

    public bool finding = false;

    public Assistant? assisting;

    public bool sidePanelShown = false;

    public SidePanelContent? sidePanel;

    public Dictionary<Guid, string> settingsQueries = new Dictionary<Guid, string> {  };

    public Dictionary<string, double> settingsScrolls = new Dictionary<string, double> {  };

    public Dictionary<Guid, HashSet<SettingsPanel.Page>> settingsAdvanced = new Dictionary<Guid, HashSet<SettingsPanel.Page>> {  };

    public void forgetSettings(Tab.ID @for)
    {
        settingsQueries[@for] = null;
        settingsAdvanced[@for] = null;
        if (!((!settingsScrolls.isEmpty)))
        {
            return;
        }
        foreach (var page in SettingsPanel.Page.allCases)
        {
            settingsScrolls[SettingsPanel.scrollKey(tab: @for, page: page)] = null;
        }
    }

    private record struct FindSpec(Tab.ID tab, string query, bool matchCase, bool wholeWords)
    {
        public Tab.ID tab { get; init; } = tab;
        public string query { get; init; } = query;
        public bool matchCase { get; init; } = matchCase;
        public bool wholeWords { get; init; } = wholeWords;
    }

    private FindSpec? findSpec;

    private ulong findGeneration = 0;

    private ulong? findAsking;

    private ulong findAsked = 0;

    private bool findFresh = false;

    private long findSteps = 0;

    private bool resettingFind = false;

    public bool findBusy
    {
        get
        {
            return (((findAsking != null) || findFresh) || (findSteps != 0));
        }
    }

    public long settingsFind = 0;

    private void resetFindState()
    {
        var web = findWeb;
        forgetFind();
        resettingFind = true;
        finding = false;
        needle = "";
        matchCase = false;
        wholeWords = false;
        resettingFind = false;
        findResult = null;
        missed = false;
        if ((web is { } __swiftOptional29))
        {
            clearFind(on: __swiftOptional29);
        }
    }

    public Loot loot
    {
        get
        {
            return Loot.of(profileID);
        }
    }

    public bool veiling = false;

    public bool snapping = false;

    public bool reviewing = false;

    public HiddenPanelPlace.Spot? hiddenPanelSpot;

    public string? hereHost
    {
        get
        {
            return curtain.host(of: active?.address);
        }
    }

    public List<Veil> hereVeils
    {
        get
        {
            return curtain.veils(on: hereHost);
        }
    }

    public string? styling;

    private void stopHiding()
    {
        veiling = false;
        picking?.stopPicking();
        picking = null;
    }

    public static readonly string keptOnScreen = "The page keeps that on screen — try ↑ for what's around it";

    public void stopPeeking()
    {
        active?.unpeek(curtain.css(on: hereHost));
    }

    private void reveil(string host)
    {
        var css = curtain.css(on: host);
        void dress(Tab tab)
        {
            if (!((curtain.host(of: tab.address) == host)))
            {
                return;
            }
            tab.arm(hiding: css);
            if (!((tab.built != null)))
            {
                return;
            }
            tab.applyVeils((css + tab.passingCSS));
        }
        foreach (var browser in Browsers.all)
        {
            foreach (var tab in ((browser.tabs + browser.parkedTabs) + browser.allPeekPages))
            {
                dress(tab);
            }
        }
        foreach (var little in LittleWindow.all)
        {
            dress(little.tab);
        }
    }

    public Offer? offering;

    public record struct Offer(Login login, bool changed, PasswordDestination destination, List<string> accounts)
    {
        public Login login { get; init; } = login;
        public bool changed { get; init; } = changed;
    }

    private long credentialOfferRevision = 0;

    private Guid? appleOfferExpiry;

    public Suggesting? suggesting;

    private bool offerAnswered = false;

    public record struct Suggesting(Tab.ID tab, CGRect spot, List<Kept> logins, List<Passkeys.Offered> passkeys, string host, bool clear, bool nameOnly, string? generation, List<AppleLogin> apple, List<AppleCode> codes, string? appleHost, bool appleConnect, bool appleOpen, string? appleOffer, bool wide, List<MeCard.Offer> contacts, List<SavedCard> cards, WKFrameInfo? frame, long? box, Uri? page, long? lit, string typed)
    {
        public Tab.ID tab { get; init; } = tab;
        public List<Kept> logins { get; init; } = logins;
        public string host { get; init; } = host;
        public bool clear { get; init; } = clear;
    }

    public Suggesting? suggestionShown
    {
        get
        {
            return suggesting.flatMap((__swiftArg39_0) => (__swiftArg39_0.choices.isEmpty ? null : __swiftArg39_0));
        }
    }

    private Tab.ID? pickedInto;

    private DispatchWorkItem? lowering;

    private (Tab.ID tab, string host, bool clear, bool name, bool wide, bool code, Tab.Fill? fill)? looked;

    private string lookedFrame = "page";

    private (Tab.ID tab, CGRect spot, bool passwords, bool name, bool code)? field;

    private long appleAsk = 0;

    public void dropOffer()
    {
        offering = null;
        appleOfferExpiry = null;
    }

    public CardOffer? cardOffering;

    public record struct CardOffer(CardSecret secret, string site, DateTimeOffset at)
    {
        public CardSecret secret { get; init; } = secret;
        public string site { get; init; } = site;
        public DateTimeOffset at { get; init; } = at;
        public string title
        {
            get
            {
                return ((secret.brand.name + " ") + CardNumber.masked)(secret.last4);
            }
        }
    }

    public void dropCardOffer()
    {
        cardOffering = null;
    }

    public long cardsChanged = 0;

    public static CardGate.Frame? gateFrame(WKFrameInfo? frame)
    {
        if (!((frame is { } __swiftOptional47) && (!__swiftOptional47.isMainFrame)))
        {
            return null;
        }
        var origin = __swiftOptional47.securityOrigin;
        return new CardGate.Frame(scheme: origin.protocol, host: origin.host, port: origin.port);
    }

    public void testSuggest(Suggesting list)
    {
        if (!(Store.testing))
        {
            return;
        }
        suggesting = list;
    }

    public ApplePairing? applePairing;

    public record struct ApplePairing(Tab.ID tab, CGRect spot)
    {
        public Tab.ID tab { get; init; } = tab;
        public CGRect spot { get; init; } = spot;
    }

    private AnyCancellable? pairingWatch;

    public void dropChoice()
    {
        appleAsk += 1;
        suggesting = null;
    }

    public List<Kept> saved = new List<Kept> {  };

    public string hunting = "";

    public bool forgetting = false;

    public record struct SiteRow(string host, List<Kept> logins)
    {
        public string host { get; init; } = host;
        public List<Kept> logins { get; init; } = logins;
    }

    public void relist()
    {
        saved = Vault.all();
    }

    public void keep(string host, string user, string password)
    {
        if (!(Vault.save(host: host, user: user, password: password)))
        {
            announce("The keychain refused it");
            return;
        }
        relist();
        announce($"Kept for {(host)}");
    }

    public void forget(Kept login)
    {
        Vault.forget(login);
        relist();
    }

    public long keep(Chromium.Found found)
    {
        long kept = 0;
        foreach (var login in found.logins)
        {
            kept += 1;
        }
        var never = Vault.never;
        found.never.forEach((__swiftArg56_0) => never.insert(__swiftArg56_0));
        Vault.never = never;
        relist();
        return kept;
    }

    public record struct FileTake(string said, long bookmarks, long already, long places, long kept, long skipped, bool cancelled)
    {
        public string said { get; init; } = said;
        public long bookmarks { get; init; } = bookmarks;
        public long already { get; init; } = already;
        public long places { get; init; } = places;
        public long kept { get; init; } = kept;
        public long skipped { get; init; } = skipped;
        public bool cancelled { get; init; } = cancelled;
    }

    public static string replacingDetail(long dropped)
    {
        string text = "Every bookmark and folder here now goes, and the file's take their place. With sync on, your other devices get the change too. A copy of the ones here is kept in Backups; to keep one of your own, cancel and choose File › Export Bookmarks…";
        if ((dropped > 0))
        {
            text += ("\n\n" + (((dropped == 1) ? "1 link in the file isn't a web address (a bookmarklet or a file, say) and won't come in." : $"{(dropped.formatted())} links in the file aren't web addresses (bookmarklets or files, say) and won't come in.")));
        }
        return text;
    }

    public enum RecallMode
    {
        history,
        clearing,
    }

    public RecallMode? recallMode;

    public bool downloadsHanging = false;

    public string recallHunt = "";

    public List<History.Trace> recentlyVisited
    {
        get
        {
            return history.recent();
        }
    }

    public record struct CaptureAsk(string host, string wants, bool once = false, bool keeps = true, bool screen = false, bool sound = false, string under = "")
    {
        public string host { get; init; } = host;
        public string wants { get; init; } = wants;
        public string id
        {
            get
            {
                return (host + wants);
            }
        }
    }

    public CaptureAsk? asking;

    private Action<WKPermissionDecision>? decide;

    private Action<long>? decideDisplay;

    private HeldQuestion? displayHeld;

    private Guid? displayRequest;

    private bool permissionBusy
    {
        get
        {
            return ((decide != null) || (asking?.screen == true));
        }
    }

    public static long? displayAnswered;

    private string askedAbout = "";

    private ulong? askedRevision;

    public void shareScreen()
    {
        answerDisplay(1);
    }

    public void shareWindow()
    {
        answerDisplay(2);
    }

    public void denyShare()
    {
        answerDisplay(0);
    }

    private void answerDisplay(long decision)
    {
        if (!((decideDisplay != null) && (asking is { } __swiftOptional57) && __swiftOptional57.screen && (DateTimeOffset.UtcNow.timeIntervalSince(__swiftOptional57.shown) > 0.5)))
        {
            return;
        }
        finishDisplay(decision);
    }

    public void cancelCapture()
    {
        cancelDisplay();
        settleCapture();
    }

    public void settleCapture(Tab @for)
    {
        if ((decideTab?.id == @for.id))
        {
            settleCapture();
        }
    }

    public void forgetCaptureChoices()
    {
        foreach (var key in Store.settings.dictionaryRepresentation().keys)
        {
            Store.settings.removeObject(forKey: key);
        }
        SiteNotifications.shared.objectWillChange.send();
        announce("Camera, microphone, location and notification choices forgotten");
    }

    public static string? locationAnswered;

    public Tab.ID? editingPin;

    public Guid? editingPinFolder;

    public long pinnedCount
    {
        get
        {
            return tabs.filter((__swiftArg61_0) => (__swiftArg61_0.pin != null)).count;
        }
    }

    public bool pinnedAsRow(Tab tab)
    {
        return Browser.pinnedAsRow(tab, rows: prefs.showsPinRows, sidebar: prefs.sidebar, splits: splits, @in: tabs);
    }

    public static bool pinnedAsRow(Tab tab, bool rows, bool sidebar, List<TabSplit> splits, List<Tab> @in)
    {
        return (((tab.pin != null) && tab.listed) && rows);
    }

    private void pin(Tab tab, bool listed, bool keepingSplit)
    {
        objectWillChange.send();
        if (!((!tab.shy) && ((tab.page == null) || keepingSplit) && (tab.pin == null)))
        {
            return;
        }
        if ((!keepingSplit))
        {
            leaveSplit(tab);
        }
        var previousGroup = tab.groupID;
        tab.groupID = null;
        removeEmptyGroup(previousGroup);
        tab.pin = tab.monogram;
        tab.extensionPinned = false;
        armSwipeClose(tab);
        tab.home = (tab.pending ?? (tab.address ?? tab.page?.url));
        tab.listed = listed;
        settlePin(tab);
        writeSession(now: true);
    }

    private bool pairChangingKind = false;

    public static bool samePage(Uri one, Uri? other)
    {
        if (!((other is { } __swiftOptional72)))
        {
            return false;
        }
        string bare(Uri url)
        {
            var text = url.absoluteString;
            while (text.hasSuffix("/"))
            {
                text.removeLast();
            }
            return text;
        }
        return (bare(one) == bare(__swiftOptional72));
    }

    public void editLetter(Tab tab)
    {
        if (!((tab.pin != null)))
        {
            return;
        }
        editingPin = tab.id;
    }

    public void endPinEdit()
    {
        if (!((editingPin != null)))
        {
            return;
        }
        editingPin = null;
        writeSession(now: true);
    }

    public bool pinsByDrag(Tab tab)
    {
        return (((((!hidesPins) && (tab.pin == null)) && (!tab.shy)) && (((split(@for: tab) == null) || (pinnableSplit(tab) != null)))) && tabs.contains)((__swiftArg76_0) => (__swiftArg76_0.id == tab.id));
    }

    public bool unpinDropped(Tab tab, long at, Guid? group = null)
    {
        if (!((tab.pin != null) && tabs.contains(where: (__swiftArg79_0) => (__swiftArg79_0.id == tab.id))))
        {
            return false;
        }
        var together = pinnedPair(of: tab).map((pair) => pair.tabs.compactMap((id) => tabs.first((__swiftArg80_0) => (__swiftArg80_0.id == id))));
        if ((together is { } __swiftOptional81))
        {
            foreach (var member in __swiftOptional81.reversed())
            {
                unpin(member, keepingSplit: true);
            }
        }
        else
        {
            unpin(tab);
        }
        var lead = (together?.first ?? tab);
        if ((group is { } __swiftOptional82) && prefs.usesTabGroups && tabGroups.contains(where: (__swiftArg83_0) => (__swiftArg83_0.id == __swiftOptional82)))
        {
            move(lead, toGroup: __swiftOptional82);
        }
        else
        {
            if (prefs.usesTabGroups)
            {
                var peers = tabs(@in: null).filter(standsInRow);
                move(lead, within: null, to: Math.Min(Math.Max(0, at), (peers.count - 1)));
            }
            else
            {
                moveDisplayedTab(lead, to: Math.Min((pinnedCount + max)(0, at), (displayedTabs.count - 1)));
            }
        }
        writeSession(now: true);
        return true;
    }

    public Tab.ID? editingTab;

    public bool namingInColumn
    {
        get
        {
            return (((editingTab != null) || (editingGroupID != null)) || (editingPinFolder != null));
        }
    }

    public string tabDraft = "";

    public bool renamingTab = false;

    public List<Suggestion> tabOffers = new List<Suggestion> {  };

    public long? tabPicked;

    public AnyCancellable? tabOffersWatch;

    public AnyCancellable? siteCardWatch;

    private string tabOriginal = "";

    public bool tabEditCard = true;

    public bool clickKeepsTabName
    {
        get
        {
            return ((prefs.tabClickKeepsName && prefs.addressLine) && (!prefs.iconColumn));
        }
    }

    public bool clickRenamesTab
    {
        get
        {
            return (prefs.tabClickRenames && (!prefs.iconColumn));
        }
    }

    private DispatchWorkItem? pendingTabClick;

    public bool renamesInPlace(Tab tab)
    {
        if (!(prefs.sidebar))
        {
            return true;
        }
        if (prefs.iconColumn)
        {
            return false;
        }
        return ((tab.pin == null) || pinnedAsRow(tab));
    }

    public void finishTabEdit(Tab.ID? of)
    {
        if (!((editingTab == of)))
        {
            return;
        }
        finishTabEdit();
    }

    public string? announcement;

    public Uri? announcedFile;

    public Tab.ID? announcedTab;

    private Tab.ID? openedBehindLast;

    public FetchGauge gauge
    {
        get
        {
            return fetches.gauge(of: profileID);
        }
    }

    public (CGPoint at, CFTimeInterval time)? lastPress;

    public DownloadTrip? flight;

    public bool downloadsEdge = false;

    public long doorBeat = 0;

    public Tab? tabInFront
    {
        get
        {
            return (((peekInFront ? peekTab : null)) ?? active);
        }
    }

    public bool copyAddressUsesSelection
    {
        get
        {
            return (prefs.copiesSelectedTabAddresses && (selectedTabLinkCount > 1));
        }
    }

    public Dictionary<Uri, string> namedDownloads = new Dictionary<Uri, string> {  };

    private Dictionary<ObjectIdentifier, Uri> emptyAnswerRetried = new Dictionary<ObjectIdentifier, Uri> {  };

    public List<Ghost> ghosts = new List<Ghost> {  };

    public record struct LastClose(Ghost.ID ghost, List<Tab.ID>? scene = null)
    {
        public Ghost.ID ghost { get; init; } = ghost;
    }

    public static LastClose? lastClose;

    public void undoClose()
    {
        Browser.lastClose = null;
        reopen();
    }

    private Dictionary<Guid, (TabGroup group, long at)> closedGroups = new Dictionary<Guid, (TabGroup group, long at)> {  };

    public enum CloseKind
    {
        clear,
        group,
        tabs,
    }

    public record struct Ghost(Uri url, string title, long index, Guid? groupID, Tab.ID? partner, bool onLeft, Tab.ID? was, Guid? batch, CloseKind kind, bool front, bool muted, Keepsake? keepsake, string? name)
    {
        public Uri url { get; init; } = url;
        public string title { get; init; } = title;
        public long index { get; init; } = index;
        public Guid? groupID { get; init; } = groupID;
        public string label
        {
            get
            {
                return (name ?? ((title.isEmpty ? Address.pretty(url) : title)));
            }
        }
    }

    public record struct Keepsake(Any state)
    {
        public Any state { get; init; } = state;
    }

    private (Guid id, CloseKind kind)? batching;

    private (Guid batch, Tab.ID? blank)? lastClear;

    public long listeningCount
    {
        get
        {
            return bag.count;
        }
    }

    public Timer? dozing;

    public DispatchSourceMemoryPressure? pressure;

    public List<WKDownload> downloading = new List<WKDownload> {  };

    public Dictionary<Tab.ID, List<HeldQuestion>> heldDialogs = new Dictionary<Tab.ID, List<HeldQuestion>> {  };

    public Dictionary<Tab.ID, NSAlert> askedOver = new Dictionary<Tab.ID, NSAlert> {  };

    public List<PaneQuestion> paneQuestions = new List<PaneQuestion> {  };

    public List<CertificateAsk> certificateAsks = new List<CertificateAsk> {  };

    public static List<string> handedOff = new List<string> {  };

    public AnyCancellable? storeWatch;

    private DispatchWorkItem? hush;

    private long zoomShown = 100;

    private bool remembering = false;

    public List<Space> spaces;

    public readonly Guid profileID;

    public Guid? spaceComing;

    public Guid? spaceHeading;

    public (Guid space, DateTimeOffset at)? quietArrival;

    public long comingSlot = 0;

    public Tab? pageAhead;

    public Guid? blankFade;

    public Dictionary<Tab.ID, long> rowKeys = new Dictionary<Tab.ID, long> {  };

    public long lastRowKey = 0;

    public Dictionary<Guid, Parked> parked = new Dictionary<Guid, Parked> {  };

    public Dictionary<long, BeyondPage> beyond = new Dictionary<long, BeyondPage> {  };

    public Guid? sharedPinOwner;

    public (Guid space, double y)? columnScrolled;

    public CGRect? columnRows;

    public Dictionary<Guid, double> mapScrolled = new Dictionary<Guid, double> {  };

    public (bool fits, double? scrolled) mapDrew = (true, null);

    public double? mapScroll(bool fits)
    {
        var scrolled = (fits ? 0 : columnScrolled.flatMap)((__swiftArg90_0) => ((__swiftArg90_0.space == spaceID) ? __swiftArg90_0.y : null));
        if (!((scrolled is { } __swiftOptional91) && (Math.Abs((__swiftOptional91 - ((mapScrolled[spaceID] ?? __swiftOptional91)))) >= 0.5)))
        {
            return null;
        }
        return __swiftOptional91;
    }

    public bool makingSpace = false;

    public bool cardComing = false;

    public Dictionary<Guid, Tab> blanksAhead = new Dictionary<Guid, Tab> {  };

    public bool spacesSpread = false;

    public bool spreadClosing = false;

    public SpreadPlace spreadShows = SpreadPlace.spaces;

    public double spreadZoom = 1;

    public Action<Space>? afterSpaceCreated;

    public Bookmark? spaceFromFolder;

    public Tab? peekTab;

    public List<Tab> peekBelow = new List<Tab> {  };

    public double peekPinch = 0;

    public bool peekFill = false;

    public Guid? peekFrom;

    public Dictionary<Tab.ID, List<Tab>> parkedPeeks = new Dictionary<Tab.ID, List<Tab>> {  };

    public bool peekMission = false;

    public long spaceStep = 1;

    public bool inScene = false;

    public bool shut = false;

    public List<Tab>? shutting;

    public bool tucked = false;

    public Guid? mergeID;

    public bool retired = false;

    public bool isOpen
    {
        get
        {
            return (((window != null) && (!shut)) && (!tucked));
        }
    }

    public bool fullScreen = false;

    public bool lightsAway
    {
        get
        {
            return (fullScreen && (!prefs.lightsInFullScreen));
        }
    }

    public bool ownLights
    {
        get
        {
            return (fullScreen && prefs.lightsInFullScreen);
        }
    }

    public bool alwaysOnTop = false;

    public void toggleAlwaysOnTop()
    {
        alwaysOnTop.toggle();
    }

    public double revealInset = 0;

    public double revealPush
    {
        get
        {
            return ((ownLights || prefs.menuBarOverPage) ? 0 : revealInset);
        }
    }

    public bool asCards
    {
        get
        {
            return ((prefs.sidebar && prefs.cards) && (((!fullScreen) || prefs.cardsInFullScreen)));
        }
    }

    public string? extensionPopup;

    public readonly bool websitePopup;

    public readonly bool privateWindow;

    public bool regularWindow
    {
        get
        {
            return ((!isPopup) && (!privateWindow));
        }
    }

    public bool showsSpaces
    {
        get
        {
            return (prefs.usesSpaces && (!privateWindow));
        }
    }

    public bool showsSpaceHeading
    {
        get
        {
            return (prefs.showsSpaceHeading && (!privateWindow));
        }
    }

    public bool isPopup
    {
        get
        {
            return (websitePopup || (extensionPopup != null));
        }
    }

    public bool usesFiles = false;

    public bool twinsJoined = false;

    public bool twinsDue = false;

    private static bool booted = false;

    public void frontBlank()
    {
        var tab = (blanksAhead.removeValue(forKey: spaceID) ?? new Tab(configuration: Web.configuration(space: spaceID)));
        adopt(tab);
        activeID = tab.id;
    }

    public bool substitutes(Substitution kind)
    {
        return kind.isOn(@in: active?.built);
    }

    private void relook()
    {
        Favicons.shared.relook(tabs.filter((__swiftArg96_0) => (!__swiftArg96_0.asleep)));
        redusk();
    }

    private List<Tab> lifted(Guid from, List<Tab> besides)
    {
        return LittleWindow.parked(beside: this, space: from).filter((tab) => (!besides.contains)((__swiftArg97_0) => (__swiftArg97_0.id == tab.id)));
    }

    private static bool alike(List<double> made, List<double> written)
    {
        return ((made.count == written.count) && zip(made, written).allSatisfy)((__swiftArg99_0, __swiftArg99_1) => (Math.Abs((__swiftArg99_0 - __swiftArg99_1)) < 1e-9));
    }

    public void sharedPinsChanged()
    {
        foreach (var space in new Array(parked.keys))
        {
            pinsChanged(@in: space);
        }
        pinsChanged(@in: spaceID);
    }

    private static string folder(Uri of)
    {
        var path = of.path().lowercased();
        return (path.hasSuffix("/") ? path : (path + "/"));
    }

    public void writeRow(Guid space, Session.Shape shape, bool now)
    {
        if (usesFiles)
        {
            Session.write(now: now, space: space, shape);
        }
        else
        {
            @record.rows[space.uuidString] = shape;
            if (now)
            {
                Browsers.save(now: true);
            }
            else
            {
                Browsers.saveSoon();
            }
        }
    }

    public void becomePrimary()
    {
        takeFiles();
        Store.settings.set(spaceID.uuidString, forKey: "space.current");
        window?.saveFrame(usingName: Browsers.sceneID);
    }

    public void leaveFiles()
    {
        if (!(usesFiles))
        {
            return;
        }
        flushSession();
        @record.rows = allRows();
        usesFiles = false;
    }

    public bool kept(Tab tab)
    {
        var url = (tab.pending ?? tab.address);
        return ((((!tab.shy) && (!tab.bench)) && (tab.held == null)) && ((((url?.scheme?.hasPrefix("http") == true) || (url?.isFileURL == true)) || (tab.page != null))));
    }

    public void writeSession(bool now, Guid space, Parked row)
    {
        var groups = (row.groups ?? readRow(space).groups);
        writeRow(space, session(row.tabs, active: row.active, groups: groups, splits: row.splits, aside: lifted(from: space, besides: row.tabs)), now: now);
        twinsSoon();
    }

    public void writeSessionSoon()
    {
        rememberSession();
    }

    public bool canSplit(Tab first, Tab with)
    {
        return ((((((prefs.splitView && (first.id != with.id)) && (!first.bench)) && (!with.bench)) && (first.shy == with.shy)) && tabs.contains(where: (__swiftArg112_0) => (__swiftArg112_0.id == first.id))) && tabs.contains(where: (__swiftArg113_0) => (__swiftArg113_0.id == with.id)));
    }

    public void restoreSplits(List<TabSplit> saved)
    {
        splits = saved;
    }

    public HashSet<TabSplit.Edge> groupDropSides(Tab source, Tab onto)
    {
        return new Set(TabSplit.Edge.allCases.filter((__swiftArg117_0) => (groupDrop(source, onto: onto, on: __swiftArg117_0) != null)));
    }

    public bool dropsOnWholeSplit(Tab dragged, Tab onto)
    {
        return (split(@for: onto).map((__swiftArg118_0) => (!__swiftArg118_0.contains)(dragged.id)) ?? false);
    }

    public void addPaneKey()
    {
        if ((pickedSplit == null) && (activeSplit != null))
        {
            return addPaneToSplit();
        }
        startSplit();
    }

    public void setSplitFraction(Guid id, double fraction)
    {
        if (!(fraction.isFinite))
        {
            return;
        }
        setSplitSizes(id, new[] { fraction, (1 - fraction) });
    }

    public List<Tab> pickedTabs
    {
        get
        {
            return selectableTabs.filter((__swiftArg131_0) => selectedTabIDs.contains(__swiftArg131_0.id));
        }
    }

    public bool isPickedAmongOthers(Tab tab)
    {
        return (selectedTabIDs.contains(tab.id) && (visibleSelectedTabCount > 1));
    }

    private bool joins(Tab tab, Tab kindOf)
    {
        if (!((tab.pin != null) && (kindOf.pin != null) && (tab.listed != kindOf.listed)))
        {
            return true;
        }
        if (prefs.showsPinRows)
        {
            return false;
        }
        if (((pinnedPair(of: tab) != null) || (pinnedPair(of: kindOf) != null)))
        {
            return false;
        }
        tab.listed = kindOf.listed;
        return true;
    }

    private string launchDraft = "";

    private Uri? addressForField(bool inPeek)
    {
        var url = (inPeek ? peekTab?.shownURL : active?.shownURL);
        return url.flatMap(Address.withoutCredentials);
    }

    private string shownAddress(bool inPeek)
    {
        return (addressForField(inPeek: inPeek).map((__swiftArg145_0) => Address.displayed(__swiftArg145_0)) ?? "");
    }

    private void putAway()
    {
        if (launching)
        {
            dismiss();
            return;
        }
        summoning = false;
        cycling = false;
        if (!((active?.isBlank == false)))
        {
            return;
        }
        editing = false;
        typed = "";
    }

    private record struct OwnBoxWatch(Tab.ID tab, string extensionID, bool trusted)
    {
        public Tab.ID tab { get; init; } = tab;
        public string extensionID { get; init; } = extensionID;
        public bool trusted { get; init; } = trusted;
    }

    private OwnBoxWatch? ownBoxWatch;

    public static string ownBoxKey(string extensionID)
    {
        return $"extensions.newtab.ownbox.{(extensionID)}";
    }

    private bool stillWatching(OwnBoxWatch watch)
    {
        return (((activeID == watch.tab) && typed.isEmpty) && (editing != watch.trusted));
    }

    public static readonly string ownBox = "(function () {\n  var el = document.activeElement;\n  for (var i = 0; el && el.shadowRoot && el.shadowRoot.activeElement && i < 32; i++) el = el.shadowRoot.activeElement;\n  if (!el || el === document.body || el === document.documentElement) return false;\n  if (el.disabled || el.readOnly) return false;\n  if (el.isContentEditable || el.tagName === 'TEXTAREA') return true;\n  if (el.tagName !== 'INPUT') return false;\n  return ['', 'text', 'search', 'url', 'email', 'tel', 'number'].indexOf((el.getAttribute('type') || '').toLowerCase()) >= 0;\n})()";

    private long endOfGroup(Guid id, List<Tab> @in)
    {
        return ((@in.lastIndex((__swiftArg150_0) => ((__swiftArg150_0.pin == null) && (__swiftArg150_0.groupID == id))).map((__swiftArg151_0) => (__swiftArg151_0 + 1)) ?? @in.firstIndex)((__swiftArg152_0) => (__swiftArg152_0.pin == null)) ?? @in.count);
    }

    public void closeTab(Tab tab)
    {
        if (putsAway(tab))
        {
            putAway(tab);
        }
        else
        {
            close(tab);
        }
    }

    public void keepMarkdown(MarkdownDocument document, MarkdownEditor? editor, bool shy)
    {
        var tab = new Tab(shy: shy, configuration: Web.configuration(shy: shy, space: spaceID));
        prepare(tab);
        tab.takeMarkdown(document, editor: editor);
        tabs.append(tab);
        select(tab);
        announce($"Kept {(document.url.lastPathComponent)} open — it has unsaved changes");
    }

    private void comeBackIfShut()
    {
        if (shut && (!isPopup) && (!tucked))
        {
            Browsers.show(this);
        }
        else
        {
            if ((!isPopup) && (window is { } __swiftOptional156) && __swiftOptional156.isMiniaturized)
            {
                __swiftOptional156.deminiaturize(null);
            }
        }
    }

    public bool canPutAway(Tab tab)
    {
        return (((((prefs.usesTabGroups && (group(of: tab) != null)) && (!tab.asleep)) && (!tab.isBlank)) && (!tab.bench)) && (tab.address != null));
    }

    public void putAway(Tab tab)
    {
        if (!(tabs.contains(where: (__swiftArg157_0) => (__swiftArg157_0.id == tab.id))))
        {
            return;
        }
        if (!(tab.reviewMarkdownChanges()))
        {
            return;
        }
        closePeek(@for: tab);
        leaveSplit(tab);
        heldDialogs.removeValue(forKey: tab.id)?.forEach((__swiftArg158_0) => __swiftArg158_0.dismiss());
        dropQuestions(@for: tab.id);
        dropCertificateAsks(@for: tab.id);
        forgetCertificates(@for: tab.id);
        if ((floating == tab.id))
        {
            land(covering: false);
        }
        if ((pictured == tab.id))
        {
            pictured = null;
        }
        tab.putAwayAt = tab.address;
        tab.rest();
        if ((activeID == tab.id))
        {
            leave(tab);
        }
        writeSession(now: true);
    }

    public void closeWindow()
    {
        if (toLittle("file.closeWindow"))
        {
            return;
        }
        window?.performClose(null);
    }

    public bool closePanel()
    {
        if (newsShowing)
        {
            newsShowing = false;
        }
        else
        {
            if (iphoneAsking)
            {
                iphoneAsking = false;
            }
            else
            {
                return false;
            }
        }
        return true;
    }

    private void armSwipeCloseEverywhere()
    {
        foreach (var tab in tabs)
        {
            armSwipeClose(tab);
        }
        foreach (var state in parked.values)
        {
            foreach (var tab in state.tabs)
            {
                armSwipeClose(tab);
            }
        }
    }

    private void keepEmpty(Tab tab)
    {
        typed = "";
        tab.draft = "";
        editing = false;
        focusRequest += 1;
    }

    private void closeEmptyWindow(Tab tab)
    {
        if (keepsEmptyTab)
        {
            keepEmpty(tab);
        }
        else
        {
            NSApp.keyWindow?.performClose(null);
        }
    }

    public bool keepsEmptyTab
    {
        get
        {
            return (prefs.keepWindowAfterLast || ((showsSpaces && (spaces.count > 1))));
        }
    }

    public void closeOthers(Tab but)
    {
        select(but);
        var kept = (split(@for: but)?.tabs ?? new[] { but.id });
        closeTogether(tabs.filter((__swiftArg162_0) => (!kept.contains)(__swiftArg162_0.id)));
        select(but);
    }

    private void closeGoing(List<Tab> going)
    {
        foreach (var tab in going.reversed())
        {
            close(tab);
        }
    }

    public void startFreshAgain()
    {
        var going = tabs.filter((__swiftArg167_0) => ((((__swiftArg167_0.pin == null) && (__swiftArg167_0.name == null)) && (!__swiftArg167_0.bench)) && (group(of: __swiftArg167_0) == null)));
        if ((!going.isEmpty))
        {
            closingTogether((batch) => clear(going, batch: batch));
        }
        if ((active?.isBlank != true))
        {
            newTab();
        }
    }

    public List<ClosedWindows.Entry> recentlyClosedWindows
    {
        get
        {
            return ClosedWindows.all(profileID: profileID);
        }
    }

    public void restoreClosedWindow(Guid id)
    {
        ClosedWindows.restore(id);
    }

    public void moveToWindow(Tab tab, Browser? target, NSPoint? at = null)
    {
        moveToWindow(new[] { tab }, target, at: at);
    }

    public bool canTearOff(List<Tab> moving, Browser? to)
    {
        return (((to != null) || (tabs.count > moving.count)) || moving.contains)((__swiftArg197_0) => (!__swiftArg197_0.isBlank));
    }

    public bool isPastEdge(NSPoint point)
    {
        if (!((window is { } __swiftOptional199)))
        {
            return false;
        }
        return (!__swiftOptional199.frame.insetBy)(dx: (-12), dy: (-12)).contains(point);
    }

    public bool liftable(Tab tab)
    {
        return ((((((!isPopup) && (tab.pin == null)) && (!tab.shy)) && tab.isWeb) && (((!tab.bench) || Store.testing))) && tabs.contains)((__swiftArg201_0) => (__swiftArg201_0.id == tab.id));
    }

    public void rememberLifted(Tab tab)
    {
        remember(tab, at: tabs.count);
    }

    public void openInLittleWindow(Tab tab)
    {
        if (!(liftable(tab)))
        {
            return;
        }
        if ((!tab.wake)())
        {
            tab.revive();
        }
        if (((pictured == tab.id) || tab.inPictureInPicture))
        {
            unpicture(tab);
            tab.setPictureInPicture(false);
        }
        detach(tab);
        LittleWindow.show(tab, @for: this, front: (!Store.testing), lifted: true);
        writeSession(now: true);
    }

    public Guid addTabGroup(Tab containing)
    {
        var id = Guid.NewGuid();
        tabGroups.append(new TabGroup(id: id, name: $"Group {((tabGroups.count + 1))}", collapsed: false));
        editingGroupID = id;
        move(containing, toGroup: id);
        removeEmptyGroup(id);
        writeSession(now: true);
        return id;
    }

    public void foldAllGroups(bool fold)
    {
        if (!(tabGroups.contains(where: (__swiftArg209_0) => (__swiftArg209_0.collapsed != fold))))
        {
            return;
        }
        foreach (var index in tabGroups.indices)
        {
            tabGroups[index].collapsed = fold;
        }
        writeSession(now: true);
    }

    public bool canFoldAllGroups
    {
        get
        {
            return (prefs.usesTabGroups && tabGroups.contains)((__swiftArg210_0) => (!__swiftArg210_0.collapsed));
        }
    }

    public bool canUnfoldAllGroups
    {
        get
        {
            return (prefs.usesTabGroups && tabGroups.contains)((__swiftArg211_0) => __swiftArg211_0.collapsed);
        }
    }

    public void removeTabGroup(Guid id)
    {
        if (!(tabGroups.contains(where: (__swiftArg212_0) => (__swiftArg212_0.id == id))))
        {
            return;
        }
        foreach (var tab in tabs)
        {
            tab.groupID = null;
        }
        tabGroups.removeAll((__swiftArg213_0) => (__swiftArg213_0.id == id));
        arrangeGroupedTabs();
        if ((editingGroupID == id))
        {
            editingGroupID = null;
        }
        writeSession(now: true);
    }

    public void move(Tab tab, GroupDropTarget toGroup, bool detaching = false)
    {
        undoableMove(() => carry(tab, toGroup: toGroup, detaching: detaching));
    }

    public void move(Tab tab, Tab.ID? outOfGroupBefore)
    {
        if (!(prefs.usesTabGroups && carried(with: tab).contains(where: (__swiftArg222_0) => (group(of: __swiftArg222_0) != null))))
        {
            return;
        }
        undoableMove(() => carry(tab, beforeLoose: outOfGroupBefore));
    }

    private (ulong membership, Dictionary<Guid?, List<Tab>> buckets)? groupedRow;

    private Dictionary<Guid?, List<Tab>> grouped()
    {
        if ((groupedRow is { } __swiftOptional230) && (__swiftOptional230.membership == Tab.membership))
        {
            return __swiftOptional230.buckets;
        }
        var buckets = grouping(tabs);
        groupedRow = (Tab.membership, buckets);
        return buckets;
    }

    public List<Tab> visibleTabs(TabGroup @in)
    {
        return visible(@in, among: tabs(@in: @in.id), off: pairedOff);
    }

    private List<Tab> visible(TabGroup group, List<Tab> among, HashSet<Tab.ID> off)
    {
        var shown = among.filter((__swiftArg231_0) => (!off.contains)(__swiftArg231_0.id));
        return (group.collapsed ? shown.filter((__swiftArg232_0) => (__swiftArg232_0.id == ((activeSplit?.left ?? activeID)))) : shown);
    }

    private void removeEmptyGroup(Guid? id)
    {
        if (!((id is { } __swiftOptional233) && (!tabs.contains)(where: (__swiftArg234_0) => (__swiftArg234_0.groupID == __swiftOptional233))))
        {
            return;
        }
        tabGroups.removeAll((__swiftArg235_0) => (__swiftArg235_0.id == __swiftOptional233));
        if ((editingGroupID == __swiftOptional233))
        {
            editingGroupID = null;
        }
    }

    private bool countsForTabKeys(Tab tab)
    {
        return ((!hides)(tab) && prefs.tabKeyPins.includes(isPin: (tab.pin != null), shownAsRow: pinnedAsRow(tab)));
    }

    public bool commandHeld = false;

    public bool spaceKeysHeld = false;

    public void clearTabSelection()
    {
        if ((!selectedTabIDs.isEmpty))
        {
            selectedTabIDs.removeAll();
        }
        selectionAnchor = null;
    }

    private List<Tab> selectableTabs
    {
        get
        {
            return shownTabs.flatMap((tab) => (split(@for: tab).map((pair) => pair.tabs.compactMap((id) => tabs.first((__swiftArg239_0) => (__swiftArg239_0.id == id)))) ?? new[] { tab }));
        }
    }

    public long visibleSelectedTabCount
    {
        get
        {
            return selectableTabs.filter((__swiftArg240_0) => selectedTabIDs.contains(__swiftArg240_0.id)).count;
        }
    }

    public long selectedTabLinkCount
    {
        get
        {
            return selectedTabLinks.count;
        }
    }

    public List<string> selectedTabLinks
    {
        get
        {
            return selectableTabs.compactMap((tab) => (selectedTabIDs.contains(tab.id) ? tab.address?.absoluteString : null));
        }
    }

    public void switchTabs(bool backwards)
    {
        if (!((activeID is { } __swiftOptional243)))
        {
            return;
        }
        tabSwitcher.partners = switcherPartners;
        tabSwitcher.step(row: switcherRow, current: (activeSplit?.left ?? __swiftOptional243), backwards: backwards, moons: LittleWindow.stacked, behindFirst: prefs.switcherBehindFirst);
    }

    public List<Tab.ID> switcherPlanet
    {
        get
        {
            return tabSwitcher.ordered(row: switcherRow, current: (activeSplit?.left ?? activeID), behindFirst: prefs.switcherBehindFirst);
        }
    }

    private Browser tabDestination
    {
        get
        {
            if (!(websitePopup))
            {
                return this;
            }
            if ((active?.shy == true) && prefs.privateTabsInSeparateWindow)
            {
                return Browsers.privateWindow(profile: profileID, (__swiftArg251_0) => __swiftArg251_0);
            }
            var destination = Browsers.ensureWindow();
            destination.switchSpace(to: spaceID);
            return destination;
        }
    }

    public static bool extensionPageGoesToRegularWindow(bool privateWindow)
    {
        return privateWindow;
    }

    private WKWebViewConfiguration websiteConfiguration(Tab @for)
    {
        return (@for.shy ? Web.configuration(shy: true, space: spaceID, store: (@for.store.isPersistent ? null : @for.store)) : Web.configuration(space: spaceID));
    }

    public Tab benchOpen(Uri url, bool shy = false, bool agent = false)
    {
        var shy = (shy || privateWindow);
        var url = Browser.page(url);
        var tab = new Tab(shy: shy, bench: true, configuration: (shy ? Web.configuration(shy: true, space: spaceID) : (Browser.extensionConfiguration(@for: url, profileID: profileID) ?? Web.configuration(space: spaceID))));
        tab.agent = agent;
        prepare(tab);
        tabs.append(tab);
        tab.go(to: url);
        return tab;
    }

    public void arrive(Uri url)
    {
        if ((active is { } __swiftOptional254) && __swiftOptional254.isBlank && typed.isEmpty && (!__swiftOptional254.floating))
        {
            __swiftOptional254.go(to: url);
            editing = false;
        }
        else
        {
            open(url, foreground: true);
        }
    }

    public Tab? pinned(Uri at)
    {
        var pins = tabs.filter((__swiftArg255_0) => ((((__swiftArg255_0.pin != null) && (!__swiftArg255_0.shy)) && (!__swiftArg255_0.bench)) && (!hides)(__swiftArg255_0)));
        return (pins.first((__swiftArg256_0) => (__swiftArg256_0.home.map((__swiftArg257_0) => Browser.samePage(at, __swiftArg257_0)) ?? false)) ?? pins.first)((__swiftArg258_0) => Browser.samePage(at, __swiftArg258_0.address));
    }

    public void openInSplit(Uri url)
    {
        if (!(prefs.splitView))
        {
            return;
        }
        openInSplit(open(url, foreground: false, from: active));
    }

    public void openLinkBeside(Uri url, Tab from)
    {
        if (!(tabs.contains(where: (__swiftArg259_0) => (__swiftArg259_0.id == from.id))))
        {
            return;
        }
        var tab = open(url, foreground: false, from: from, link: true);
        pair(tab, with: from, onLeft: false);
    }

    public void openShy(Uri url)
    {
        withPrivateTabDestination((__swiftArg260_0) => __swiftArg260_0.addPrivateTab(at: url));
    }

    private void addPrivateTab(Uri at)
    {
        var tab = new Tab(shy: true, configuration: Web.configuration(shy: true, space: spaceID));
        adopt(tab);
        tab.go(to: at);
        leaving();
        activeID = tab.id;
        typed = "";
        editing = false;
    }

    public Guid? openInTabGroup(List<Uri> urls, string named)
    {
        if (!(prefs.usesTabGroups && (!urls.isEmpty)))
        {
            return null;
        }
        var opened = urls.enumerated().map((index, url) => open(url, foreground: (index == 0), atEnd: true, mayWait: true));
        var id = addTabGroup(containing: opened[0]);
        renameTabGroup(id, to: named);
        editingGroupID = null;
        foreach (var tab in opened.dropFirst())
        {
            move(tab, toGroup: id);
        }
        return id;
    }

    public Tab newTabByHand()
    {
        return (prefs.newTabsArePrivate ? newShyTab() : newTab());
    }

    public void beginPrivate()
    {
        dropIdleBlanks(besidesPrivate: addBlankPrivateTab().id);
    }

    public Tab newShyTab()
    {
        return withPrivateTabDestination((__swiftArg261_0) => __swiftArg261_0.addBlankPrivateTab());
    }

    private void dropIdleBlanks(Tab.ID? besidesPrivate)
    {
        if (!((besidesPrivate is { } __swiftOptional263) && tabs.contains(where: (__swiftArg264_0) => ((__swiftArg264_0.id == __swiftOptional263) && __swiftArg264_0.shy))))
        {
            return;
        }
        var regular = tabs.filter((__swiftArg265_0) => ((!__swiftArg265_0.shy) && (!__swiftArg265_0.bench)));
        var idle = regular.filter(isIdleBlank);
        if (!((!idle.isEmpty) && (idle.count == regular.filter((__swiftArg266_0) => (__swiftArg266_0.pin == null)).count)))
        {
            return;
        }
        foreach (var tab in idle)
        {
            close(tab);
        }
    }

    private bool isIdleBlank(Tab tab)
    {
        return (((((tab.pin == null) && tab.isBlank) && tab.draft.isEmpty) && (split(@for: tab) == null)) && (group(of: tab) == null));
    }

    public void showRow(List<Tab> row, Tab.ID? active, List<TabSplit> splits = new List<TabSplit> {  }, bool blank = false)
    {
        splits = splits;
        tabs = row;
        if ((active == null) && blank)
        {
            return frontBlank();
        }
        activeID = (active ?? row.first?.id);
    }

    public void insert(Tab tab, long at)
    {
        tabs.insert(tab, at: safeInsertionIndex(at));
        rememberSession();
    }

    private void adopt(Tab tab)
    {
        prepare(tab);
        tabs.append(tab);
        if ((activeID == null))
        {
            activeID = tab.id;
        }
    }

    private void leaving(Guid? spaceRequest = null)
    {
        if (!(prefs.floatsOnLeave && ((spaceFloat.pending == null) || (spaceFloat.pending == spaceRequest))))
        {
            return;
        }
        if ((active is { } __swiftOptional273) && __swiftOptional273.meetPiPArmed && MeetPiP.applies(__swiftOptional273.built?.url))
        {
            return;
        }
        lift(active, quietly: true, otherwise: otherPane, spaceRequest: spaceRequest);
    }

    public bool hasPictureInPicture
    {
        get
        {
            return hasPictureInPicture(besides: null);
        }
    }

    public bool liftedAway = false;

    private bool liftedOffscreen = false;

    private bool windowWasParked = false;

    private bool watchingAwayMove = false;

    private NSObjectProtocol? awayWatch;

    public static bool windowAway(NSWindow? window)
    {
        if (!((window is { } __swiftOptional279)))
        {
            return false;
        }
        if (__swiftOptional279.isMiniaturized)
        {
            return true;
        }
        if (!(__swiftOptional279.isVisible))
        {
            return false;
        }
        return ((!__swiftOptional279.isOnActiveSpace) || windowParked(__swiftOptional279));
    }

    private static bool windowParked(NSWindow window)
    {
        var screens = NSScreen.screens;
        var frame = window.frame;
        return ((!screens.isEmpty) && (!screens.contains))((screen) => { var onScreen = screen.frame.intersection(frame); return (((!onScreen.isNull) && (onScreen.width > 1)) && (onScreen.height > 1)); });
    }

    public void windowMoved(bool? appActive = null)
    {
        if (!((window is { } __swiftOptional281)))
        {
            return;
        }
        var active = (appActive ?? NSApp.isActive);
        var parked = Self.windowParked(__swiftOptional281);
        var wasParked = windowWasParked;
        windowWasParked = parked;
        if ((!parked))
        {
            windowVisibilityChanged(appActive: active);
        }
        else
        {
            if ((!wasParked) && __swiftOptional281.isVisible && (!__swiftOptional281.isMiniaturized) && prefs.floatsAway && (spaceFloat.pending == null) && ((active || watchingAwayMove) || liftedAway))
            {
                stopAwayWatch();
                liftAway(offscreen: true);
            }
        }
    }

    private void stopAwayWatch()
    {
        watchingAwayMove = false;
        if ((awayWatch is { } __swiftOptional282))
        {
            NotificationCenter.@default.removeObserver(__swiftOptional282);
        }
        awayWatch = null;
    }

    public void appBack()
    {
        stopAwayWatch();
        windowReturned(appActive: true);
    }

    public Tab.ID? pictured;

    public WKFrameInfo? picturedFrame;

    public WKFrameInfo? floatingFrame;

    public void clearPictureInPicture(Tab @for)
    {
        @for.setPictureInPicture(false);
        if ((pictured == @for.id))
        {
            pictured = null;
            picturedFrame = null;
        }
    }

    private record struct SubframeLift(PageView page, NSImage? shot, StageView? stage, List<Tab.ID> held, bool quietly, Tab? otherwise, Guid? spaceRequest)
    {
        public PageView page { get; init; } = page;
        public NSImage? shot { get; init; } = shot;
        public StageView? stage { get; init; } = stage;
        public List<Tab.ID> held { get; init; } = held;
        public bool quietly { get; init; } = quietly;
        public Tab? otherwise { get; init; } = otherwise;
        public Guid? spaceRequest { get; init; } = spaceRequest;
    }

    private (Tab.ID tab, NSImage picture)? leftAs;

    private (Tab.ID tab, NSImage picture)? landed;

    public void askFocus()
    {
        focusRequest += 1;
    }

    public void fieldFocused(NSWindow @in)
    {
        focusAsked = null;
        letGo(@in: @in);
    }

    public void stepSummon()
    {
        cycling = true;
        walk(1);
    }

    public void landSummon()
    {
        summonHeld = false;
        if (!(cycling))
        {
            return;
        }
        cycling = false;
        if (!((picked != null)))
        {
            return;
        }
        submit();
    }

    private bool summonHeld = false;

    public void searchTabsKey()
    {
        if (summoning && editing && summonHeld && (!offers.isEmpty))
        {
            stepSummon();
        }
        else
        {
            if (summoning && editing)
            {
                if ((active?.isBlank == false))
                {
                    putAway();
                }
                else
                {
                    dismiss();
                }
            }
            else
            {
                summon();
            }
        }
    }

    private void pickTop()
    {
        if (!((offers.first?.canBePickedWhileTyping(typed, ending: ending) == true)))
        {
            return;
        }
        picked = 0;
        typing.pickedByTyping = true;
    }

    public static long relevance(Tab of, List<string> to, string whole)
    {
        var name = of.label.lowercased();
        var raw = (((of.name ?? "")).isEmpty ? of.title.lowercased() : "");
        var extra = (((!raw.isEmpty) && (raw != name)) ? raw : "");
        var address = (of.address.map((__swiftArg297_0) => Address.pretty(__swiftArg297_0).lowercased()) ?? "");
        if (((name.hasPrefix(whole) || (((!extra.isEmpty) && extra.hasPrefix(whole)))) || address.hasPrefix(whole)))
        {
            return 3;
        }
        var text = (extra.isEmpty ? (((name + " ") + address)) : (((((name + " ") + extra) + " ") + address)));
        var parts = text.split((__swiftArg298_0) => ((!__swiftArg298_0.isLetter) && (!__swiftArg298_0.isNumber)));
        if (to.allSatisfy((word) => parts.contains((__swiftArg299_0) => __swiftArg299_0.hasPrefix(word))))
        {
            return 2;
        }
        if ((whole.count >= 2) && to.allSatisfy((__swiftArg300_0) => text.contains(__swiftArg300_0)))
        {
            return 1;
        }
        return 0;
    }

    private (string template, List<string> words)? pastSearches;

    public void stopCompleting()
    {
        ending = null;
    }

    public bool addressLineInSight
    {
        get
        {
            if (!(prefs.addressLine && (!frontFillsHere)))
            {
                return false;
            }
            if (prefs.toolbar)
            {
                return true;
            }
            if (folded)
            {
                return false;
            }
            return (!prefs.iconColumn);
        }
    }

    public void edit(bool inAddressLine = false, bool floating = false)
    {
        inlineEdit = ((!floating) && ((inAddressLine || ((addressLineInSight && (!prefs.floatingAddressOnCommand))))));
        if (editing && (!summoning) && (!launching) && (active?.isBlank == false))
        {
            putAway();
            return;
        }
        var words = wordsToCarry;
        summoning = false;
        launching = false;
        var peek = (((words == null) && peekInFront) && (addressForField(inPeek: true) != null));
        typed = (words ?? shownAddress(inPeek: peek));
        editing = true;
        editingPeek = peek;
        focusRequest += 1;
    }

    public void submit(Uri address)
    {
        var fromSwitcher = (summoning && (active?.isBlank == false));
        summoning = false;
        goFromField(to: address, fromSwitcher: fromSwitcher, aside: false, front: false, typedAddress: true);
    }

    private void magnifySpread(double by)
    {
        magnifySpread(to: (spreadZoom * by));
    }

    private void magnifySpread(double to)
    {
        var wanted = Math.Min(3, Math.Max(0.4, to));
        if (!((Math.Abs((wanted - spreadZoom)) > 0.004)))
        {
            return;
        }
        spreadZoom = wanted;
        announce($"{(checked((long)(((wanted * 100)).rounded())))}%");
    }

    public bool canDusk
    {
        get
        {
            return canDusk(active);
        }
    }

    public bool canDusk(Tab? tab)
    {
        return (((prefs.darkensPages && (!Dusk.shared.paused)) && Dusk.frameIsDark) && (Dusk.host(of: tab?.pageAddress) != null));
    }

    public void pauseDusk()
    {
        if (!(prefs.darkensPages))
        {
            return;
        }
        Dusk.shared.pause((!Dusk.shared.paused));
        announce((Dusk.shared.paused ? "Pages as their sites made them, until ⌥⇧⌘D" : "Light pages darkened again"));
    }

    public void reload(bool fromOrigin = false)
    {
        foreach (var tab in reloadTargets(fromOrigin: fromOrigin))
        {
            tab.reload(fromOrigin: fromOrigin);
        }
    }

    private Tab? siteDataReloadTab
    {
        get
        {
            return (littleInFront?.tab ?? ((peekInFront ? peekTab : active)));
        }
    }

    public LittleWindow? littleInFront
    {
        get
        {
            return LittleWindow.owning(NSApp.keyWindow);
        }
    }

    public bool canClearSiteAndReload
    {
        get
        {
            return (SiteDataReload.site(at: siteDataReloadTab?.siteDataReloadAddress) != null);
        }
    }

    public void clearSiteAndReload()
    {
        siteDataReloadTab?.clearSiteAndReload();
    }

    public void back()
    {
        active?.back();
    }

    public void forward()
    {
        active?.forward();
    }

    public Tab openHistoryURL(Uri url, Tab? from = null, bool foreground = false)
    {
        var source = (from ?? active);
        var opened = open(url, foreground: foreground, from: source, mayWait: (!foreground), link: true);
        sayOpenedBehind(foreground);
        return opened;
    }
}

partial class Browser
{
    private void sayOpenedBehind(bool foreground)
    {
        if (!((!foreground) && folded && (!isPopup) && prefs.saysOpenedBehind))
        {
            return;
        }
        announce("Opened in a new tab", tab: openedBehindLast.flatMap((id) => (tabs.contains((__swiftArg324_0) => (__swiftArg324_0.id == id)) ? id : null)));
    }

    public void webView(WKWebView webView, WKNavigationAction navigationAction, WKDownload didBecome)
    {
        if ((tab(@for: webView)?.agent == true))
        {
            return refuseAgentDownload(didBecome);
        }
        keep(didBecome, from: webView);
        dropEmpty(webView);
    }

    public void webView(WKWebView webView, WKNavigationResponse navigationResponse, WKDownload didBecome)
    {
        if ((tab(@for: webView)?.agent == true))
        {
            return refuseAgentDownload(didBecome);
        }
        keep(didBecome, from: webView);
        dropEmpty(webView);
    }

    public void webView(WKWebView webView, WKDownload contextMenuDidCreateDownload)
    {
        keep(contextMenuDidCreateDownload, from: webView);
    }

    public void forgetDownloads(WKWebsiteDataStore of)
    {
        foreach (var entry in fetches.entries)
        {
            cancelDownload(entry);
        }
    }

    public void webView(WKWebView webView, WKSecurityOrigin requestMediaCapturePermissionFor, WKFrameInfo initiatedByFrame, WKMediaCaptureType type, Action<WKPermissionDecision> decisionHandler)
    {
        askedForCapture(webView, origin: requestMediaCapturePermissionFor, frame: initiatedByFrame, type: type, decisionHandler: decisionHandler);
    }

    public static WKPermissionDecision extensionPermission(string name, WKSecurityOrigin origin, WKWebView @in)
    {
        return extensionPermission(name, scheme: origin.protocol, host: origin.host, persistent: @in.configuration.websiteDataStore.isPersistent);
    }

    public static bool extensionScheme(string scheme)
    {
        return new[] { "chrome-extension", "webkit-extension" }.contains(scheme.lowercased());
    }

    public void webView(WKWebView webView, Action<CGRect> getWindowFrameWithCompletionHandler)
    {
        getWindowFrameWithCompletionHandler(windowFrame(@for: webView));
    }
}

partial class Browser
{
    public static string? twiceAnswerForTest;

    public static List<string> revealedForTest = new List<string> {  };

    public static string? takeName(Dictionary<Uri, string> named, Uri? asked, Uri? answered)
    {
        return (asked.flatMap((__swiftArg345_0) => named.removeValue(forKey: __swiftArg345_0)) ?? answered.flatMap)((__swiftArg346_0) => named.removeValue(forKey: __swiftArg346_0));
    }

    public static Func<Uri, bool>? checksFolderForTest;

    private static List<(Browser, FetchEntry)>? waitingAfterRefusal;

    public static Func<string, Uri?>? picksForTest;

    private void saved(Uri @file, Uri? from, bool keepsAddress = true)
    {
        loot.add(new Keep(name: @file.lastPathComponent, from: (from?.host() ?? ""), path: @file.path, date: DateTimeOffset.UtcNow, address: (keepsAddress ? Keep.address(of: from) : null)));
        announce($"Saved {(@file.lastPathComponent)}", @file: @file);
    }

    public static bool movesAfterRefusal(FetchEntry entry, Error error)
    {
        return ((((entry.inDefaultFolder && (!entry.askedAfterRefusal)) && (entry.completedBytes == 0)) && entry.canRetry) && FetchEntry.refusedByFolder(error));
    }

    private void keepDownloadsFolder(Uri folder, Uri @for)
    {
        if (!((folder.standardizedFileURL != @for.standardizedFileURL) && (downloadsFolder.standardizedFileURL == @for.standardizedFileURL)))
        {
            return;
        }
        if (prefs.usesSpaces && (space.downloads != null))
        {
            setSpaceDownloads(space.id, to: folder);
        }
        else
        {
            if ((Profiles.shared.profile(profileID).downloads != null))
            {
                Profiles.shared.setDownloads(profileID, to: folder);
            }
            else
            {
                prefs.downloads = folder;
            }
        }
    }
}

internal sealed class PrintSheet : NSObject
{
    private readonly Action done;

    private readonly Cancellations cancellations;

    public PrintSheet(Tab tab, Action done)
    {
        var cancellations = (tab.printCancellations ?? new Cancellations(site: Self.site(of: tab)));
        tab.printCancellations = cancellations;
        this.cancellations = cancellations;
        this.done = done;
    }

    public sealed class Cancellations
    {
        public readonly string? site;

        public List<DateTimeOffset> when = new List<DateTimeOffset> {  };

        public Cancellations(string? site)
        {
            this.site = site;
        }
    }

    public static bool allows(Tab tab)
    {
        return (((tab.printCancellations?.when.count ?? 0)) < 2);
    }
}

partial class Browser
{
    public Tab? pageTab(InternalPage.Kind kind)
    {
        return tabs.first((__swiftArg356_0) => (__swiftArg356_0.page?.kind == kind));
    }
}
