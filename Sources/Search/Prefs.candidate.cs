// Generated from Sources/Search/Prefs.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum Glyph
{
    letters,
    icons,
}

internal static class GlyphRawValues
{
    public static string RawValue(Glyph value) => value switch
    {
        Glyph.letters => "letters",
        Glyph.icons => "icons",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum SpotifyRowStyle
{
    thin,
    artwork,
}

internal static class SpotifyRowStyleRawValues
{
    public static string RawValue(SpotifyRowStyle value) => value switch
    {
        SpotifyRowStyle.thin => "thin",
        SpotifyRowStyle.artwork => "artwork",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum PeekClick
{
    shift,
    optionShift,
    optionCommand,
    middle,
}

internal static class PeekClickRawValues
{
    public static string RawValue(PeekClick value) => value switch
    {
        PeekClick.shift => "shift",
        PeekClick.optionShift => "optionShift",
        PeekClick.optionCommand => "optionCommand",
        PeekClick.middle => "middle",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum TabLife : long
{
    never = 0,
    halfDay = 12,
    day = 24,
    week = 168,
    month = 720,
}

internal enum TabKeyPins
{
    all,
    squares,
    none,
}

internal static class TabKeyPinsRawValues
{
    public static string RawValue(TabKeyPins value) => value switch
    {
        TabKeyPins.all => "all",
        TabKeyPins.squares => "squares",
        TabKeyPins.none => "none",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum NewTabPlace
{
    next,
    top,
    end,
}

internal static class NewTabPlaceRawValues
{
    public static string RawValue(NewTabPlace value) => value switch
    {
        NewTabPlace.next => "next",
        NewTabPlace.top => "top",
        NewTabPlace.end => "end",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum PinSize
{
    compact,
    large,
}

internal static class PinSizeRawValues
{
    public static string RawValue(PinSize value) => value switch
    {
        PinSize.compact => "compact",
        PinSize.large => "large",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum PinCorner
{
    sharp,
    boxy,
    rounded,
    round,
}

internal static class PinCornerRawValues
{
    public static string RawValue(PinCorner value) => value switch
    {
        PinCorner.sharp => "sharp",
        PinCorner.boxy => "boxy",
        PinCorner.rounded => "rounded",
        PinCorner.round => "round",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum DownloadsOpening
{
    tab,
    popover,
    panel,
}

internal static class DownloadsOpeningRawValues
{
    public static string RawValue(DownloadsOpening value) => value switch
    {
        DownloadsOpening.tab => "tab",
        DownloadsOpening.popover => "popover",
        DownloadsOpening.panel => "panel",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum SidebarPosition
{
    left,
    right,
}

internal static class SidebarPositionRawValues
{
    public static string RawValue(SidebarPosition value) => value switch
    {
        SidebarPosition.left => "left",
        SidebarPosition.right => "right",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class SidebarDefault
{
    public static readonly string settledKey = "sidebar.settled";

    public static bool fresh(bool testing)
    {
        return (!testing);
    }

    public static void settle(UserDefaults store, bool testing, bool ranBefore)
    {
        if (!((!store.@bool)(forKey: settledKey)))
        {
            return;
        }
        store.set(true, forKey: settledKey);
        if (!(fresh(testing: testing) && (store.@object(forKey: "sidebar") == null) && (store.@object(forKey: "manner") == null)))
        {
            return;
        }
        if ((ranBefore || traces.contains(where: (__swiftArg1_0) => (store.@object(forKey: __swiftArg1_0) != null))))
        {
            store.set(false, forKey: "sidebar");
        }
    }

    public static bool ranBefore(Uri @in)
    {
        return new[] { "session.json", "windows.json", "pins.json" }.contains((__swiftArg2_0) => FileManager.@default.fileExists(atPath: @in.appendingPathComponent(__swiftArg2_0).path));
    }
}

internal static class Retired
{
    public record struct Switch(string key, string icon, string title, bool builtIn)
    {
        public string key { get; init; } = key;
        public string icon { get; init; } = icon;
        public string title { get; init; } = title;
        public bool builtIn { get; init; } = builtIn;
        public string id
        {
            get
            {
                return key;
            }
        }
    }
}

internal sealed class Preferences : ObservableObject
{
    public bool navigationLeft;

    public bool compactStrip;

    public bool bench;

    public bool benchRefused = false;

    public bool agents;

    public bool agentsRefused = false;

    public Look look;

    public HomeTheme homeTheme;

    public HomeTuning homeTuning;

    public string? homeThemeImage;

    public bool homeThemeBehindSidebar;

    public bool sidebar;

    public double sidePanelWidth;

    public SidebarPosition sidePosition;

    public bool sideHides;

    public bool slidesColumn;

    public bool roomyTabs;

    public bool showsGroupColourBelowTabs;

    public bool roomySquares;

    public PinCorner pinCorner;

    public PinSize pinSize;

    public bool doorsUp;

    public bool evenHelm;

    public bool columnStill;

    public bool wheelZoom;

    public bool extensionsAtAddress;

    public bool extensionsAtTop;

    public bool foldButton;

    public bool arcSidebar;

    public bool usesArcSidebar
    {
        get
        {
            return (((sidebar && arcSidebar) && (!iconColumn)) && (!iconsOpened));
        }
    }

    public bool sideIcons;

    public bool iconsOpened = false;

    public bool edgeOpensIcons
    {
        get
        {
            return (((shrinks && sideIcons) && iconsTurnedByFold) && (!foldStaysPut));
        }
    }

    public bool iconCrossInMiddle;

    public bool iconCrossOnEvery;

    public bool foldsToIcons;

    public bool openedIconPills;

    public bool iconsTurnedByFold;

    private bool turningByFold = false;

    public void turnIconsByFold()
    {
        turningByFold = true;
        sideIcons.toggle();
        turningByFold = false;
        iconsTurnedByFold.toggle();
    }

    private void undoFoldTurn()
    {
        turningByFold = true;
        sideIcons.toggle();
        turningByFold = false;
        iconsTurnedByFold = false;
    }

    public bool foldStaysPut;

    public bool saysOpenedBehind;

    public bool shrinks
    {
        get
        {
            return ((sidebar && foldsToIcons) && (!sideHides));
        }
    }

    public bool narrowsToIcons;

    public bool narrowed;

    public bool narrowStrip
    {
        get
        {
            return (((sidebar && (!sideIcons)) && narrowsToIcons) && narrowed);
        }
    }

    public bool stripHelm;

    public bool iconColumn
    {
        get
        {
            return (((sidebar && sideIcons) && (!iconsOpened)) || narrowStrip);
        }
    }

    public double columnWidth
    {
        get
        {
            return ((iconColumn ? Metrics.iconColumn : narrowsToIcons) ? Math.Max(Metrics.sideMin, sideWidth) : sideWidth);
        }
    }

    public double laidColumnWidth
    {
        get
        {
            return (iconsOpened ? Metrics.iconColumn : columnWidth);
        }
    }

    public bool showsPlayer;

    public bool showsSpotifyPlayer;

    public SpotifyRowStyle spotifyRowStyle;

    public double sideRow
    {
        get
        {
            return ((iconColumn ? Metrics.iconTile : roomyTabs) ? 36 : 28);
        }
    }

    public double sideTitle
    {
        get
        {
            return (roomyTabs ? 14 : 12.5);
        }
    }

    public double pinSquare
    {
        get
        {
            return SideBar.square(roomy: roomyTabs, squares: roomySquares);
        }
    }

    public double sideWidth;

    public bool cards;

    public bool cardsInFullScreen;

    public bool lightsInFullScreen;

    public bool menuBarOverPage;

    public bool floatingColumn;

    public bool squareFolded;

    public bool addressLine;

    public bool siteOnlyAddress;

    public bool pageColourAddress;

    public bool tintsAddress
    {
        get
        {
            return (siteOnlyAddress || pageColourAddress);
        }
    }

    public bool paneToolbars;

    public bool panelToolbarBeside;

    public bool panelToolbar;

    public bool floatingAddressOnCommand;

    public bool floatingAddressOnClick;

    public bool scrollbarsFade;

    public AddressWidth addressWidth;

    public AddressPlace addressPlace;

    public bool extensionsAtAddressShown
    {
        get
        {
            return ((((extensionsAtAddress && sidebar) && (!iconColumn)) && addressLine) && (!toolbar));
        }
    }

    public bool extensionsAtTopShown
    {
        get
        {
            return (extensionsAtTop && extensionsAtTopOffered);
        }
    }

    public bool glass;

    public bool glassPages;

    public double glassGrain;

    public double glassClear;

    public bool liquidTabs;

    public bool liquidPins;

    public GlassStyle glassStyle;

    public Glyph glyph;

    public Engine engine;

    public string customEngine;

    public string customSuggest;

    public Engine? shiftEngine;

    public string shiftCustom;

    public List<Keyword> keywords;

    public bool keepsSitesAwake = true;

    public bool tabsGive;

    public HashSet<string> awakeSites;

    public bool ringsKeptAwakeTabs;

    public bool popupWindows;

    public HashSet<string> popupSites;

    public Dictionary<string, HashSet<string>> appSites;

    public bool sleepsTabs;

    public bool sleepsSelfSaving;

    public bool dimsSleepingTabs;

    public bool dimsWaitingPins;

    public bool hidesBack;

    public bool hidesForward;

    public bool hidesReload;

    public long helmDoors
    {
        get
        {
            return new[] { hidesBack, hidesForward, hidesReload }.filter((__swiftArg3_0) => (!__swiftArg3_0)).count;
        }
    }

    public long rowHelmDoors
    {
        get
        {
            return (toolbar ? 0 : helmDoors);
        }
    }

    public bool footPuzzle
    {
        get
        {
            return (((!hidesExtensionsDoor) && (!toolbar)) && (!extensionsAtTopShown));
        }
    }

    public bool hidesExtensionsDoor;

    public bool hidesBookmarksDoor;

    public bool hidesProfileDoor;

    public bool hidesNewTabRow;

    public bool showsProfileDoor
    {
        get
        {
            return (Profiles.shared.several && (!hidesProfileDoor));
        }
    }

    public TabLife tabLife;

    public SleepPace sleepPace;

    public bool siteNotifications;

    public bool webMIDI;

    public bool lazyTabs;

    public bool newTabAfterLast;

    public bool keepWindowAfterLast;

    public bool closesWindowWithLastPage;

    public bool closeUnderField;

    public bool closesGroupedTabs;

    public bool closeGoesBack;

    public bool homeGrid;

    public bool homeTiles;

    public bool undoReopensTab;

    public bool switcherBehindFirst;

    public bool switcherLeavesOutPins;

    public TabKeyPins tabKeyPins;

    public bool privateTabsInSeparateWindow;

    public bool newTabsArePrivate;

    public bool newTabEveryTime;

    public bool newTabAfterCurrent;

    public bool groupsCommandLinks;

    public NewTabPlace newTabPlace;

    public bool frontLinksBeside;

    public bool swipeBackCloses;

    public bool mirrorsTabs;

    public bool movesLivePages;

    public enum StartupMode
    {
        continueLast,
        newTab,
    }

    public static class StartupModeRawValues
    {
        public static string RawValue(StartupMode value) => value switch
        {
            StartupMode.continueLast => "continue",
            StartupMode.newTab => "newTab",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public bool startsFresh;

    public bool confirmsQuit;

    public bool localMarkdown;

    public bool findCenters;

    public bool searchesSites = true;

    public bool engineSuggests;

    public bool showsTabShortcuts;

    public bool copiesSelectedTabAddresses;

    public bool showsPullRequestStatus;

    public bool showsTabMemory;

    public bool showsReading;

    public bool showsPinCounts;

    public bool developerLocal;

    public bool pinPreviews;

    public bool screenshotsInDownloads;

    public bool highContrastText;

    public bool showsAddress;

    public bool tabClickAddressOnly;

    public bool tabClickKeepsName;

    public bool tidiesTitles;

    public bool tabClickRenames;

    public bool tabsOutPinless;

    public bool tabRowDoubleClickLikeTitleBar;

    public bool clearKeepsFront;

    public bool shielded;

    public bool keepsSignIns;

    public bool sendsPrivacySignal;

    public bool triesHTTPSFirst;

    public bool detectsCaptivePortals;

    public bool removesClickIDs;

    public bool passkeys;

    public readonly bool passkeysPossible;

    public Uri downloads;

    public bool asksWhereToSave;

    public bool remembersDownloadFolder;

    public record struct DownloadScope(Guid profile, Guid? space)
    {
        public Guid profile { get; init; } = profile;
        public Guid? space { get; init; } = space;
    }

    private Dictionary<DownloadScope, (Uri @base, Uri folder)> downloadChoices = new Dictionary<DownloadScope, (Uri @base, Uri folder)> {  };

    public void rememberDownload(Uri @file, DownloadScope? @for, Uri defaultFolder)
    {
        if (!(asksWhereToSave && remembersDownloadFolder && (@for is { } __swiftOptional5)))
        {
            return;
        }
        downloadChoices[__swiftOptional5] = (defaultFolder, @file.deletingLastPathComponent());
    }

    public bool warnsDownloadingTwice;

    public bool savesPasswords;

    public bool generatesPasswords;

    public bool fillsPasswords;

    public bool offersMessageCodes;

    public bool asksBeforeFilling;

    public bool fillsContacts;

    public bool fillsCards;

    public bool applePasswords;

    public bool savesToApplePasswords;

    public bool appleStaysConnected;

    public bool welcomed;

    public bool autocorrect;

    public bool inlinePredictions;

    public double pageZoom;

    public string actualSizeTitle
    {
        get
        {
            var percent = checked((long)(((pageZoom * 100)).rounded()));
            return ((percent == 100) ? "Actual Size" : $"Actual Size ({(percent)}%)");
        }
    }

    public static readonly List<double> zooms = stride(from: 50, through: 300, by: 5).map((__swiftArg6_0) => (checked((double)(__swiftArg6_0)) / 100));

    public bool darkensPages;

    public bool capturesPages;

    public bool copiesCapturesOnly;

    public bool hidingShapes;

    public bool sitesStyles;

    public bool userScripts;

    public bool inspectorChrome;

    public bool inspectorDark;

    public bool autoScroll;

    public bool videoKeys;

    public bool meetPiP;

    public bool wheelGlides;

    public bool bounces;

    public FastPages fastPages;

    public bool lightMotion;

    public bool instantMotion;

    public bool animatesDownloads;

    public bool snappySpaces;

    public PeekClick peekClick;

    public bool peeksLinks;

    public bool peekStays;

    public bool peekMissionControl;

    public bool optionClickSplits;

    public bool splitControls;

    public bool singleKeyNavigation;

    public bool backspaceGoesBack;

    public bool tabHighlightsLinks;

    public bool escapeStopsLoading;

    public bool swipeTaps;

    public bool keepsMediaKeys;

    public bool pinsPeek;

    public bool readsTwins;

    public bool readerFollowsLook;

    public bool littleLinks;

    public Webmail webmail;

    public bool linksFindTabs;

    public bool sendsLinksToSpaces;

    public bool spaceButtons;

    public bool spaceDots;

    public bool spacePlus;

    public bool spaceHeading;

    public bool showsSpaceHeading
    {
        get
        {
            return (spaceHeading && usesSpaces);
        }
    }

    public bool wrapSpaces;

    public bool showsSpaceButtons
    {
        get
        {
            return (spaceButtons && usesSpaces);
        }
    }

    public bool spreadDoor;

    public bool showsSpreadDoor
    {
        get
        {
            return (spreadDoor && usesSpaces);
        }
    }

    public bool spreadPages;

    public List<SpaceRoute> spaceRoutes;

    public Guid? spaceForOtherLinks;

    public bool asksSpaceForLinks;

    public List<LinkChooser.Choice> linkChoices;

    public bool alwaysShowsDownloads;

    public bool downloadIcons;

    public bool showsDownloadSpeed;

    public bool tabNumberStays;

    public DownloadsOpening downloadsOpening;

    public bool bookmarksBar;

    public bool bookmarksInSidebar;

    public bool bookmarksNewTabOnly;

    public bool bookmarksFromMenu;

    public bool goToSelection;

    public bool offersOtherBrowsers;

    public bool sideBookmarks
    {
        get
        {
            return ((sidebar && bookmarksBar) && bookmarksInSidebar);
        }
    }

    public bool bookmarksIconsOnly;

    public bool showsLinks;

    public bool holdsHistory;

    public bool floatFlicks;

    public bool floatMinimizes;

    public bool floatsAway;

    public bool waitsForPlay;

    public bool playsSound;

    public string translateTarget;

    public HashSet<string> translateAlways;

    public bool floatsOnLeave;

    public bool sitesInPanel = true;

    public List<PanelSites.Own> panelOwnSites;

    public string panelSite;

    public FloatStyle floatStyle;

    public bool floatYouTubeSkipAd;

    public bool escapeTwice;

    public bool keepsWindow;

    public bool fullScreenInWindow;

    public bool installsUpdates;

    public bool showsUpdateReady;

    public long updateHiddenBuild;

    public bool usesSpaces;

    public bool spacesOnCommand;

    public static readonly string spacesOnCommandKey = "spaces.commandNumbers";

    public bool profileExtensions;

    public bool profilesInOneWindow;

    public bool usesTabGroups = true;

    public bool listsPins;

    public bool listedPinsTiles;

    public bool pinFolders;

    public bool pinFolderPeek;

    public bool folderKeepsOpen;

    public bool tabPreviews;

    public bool pinsGoHome;

    public bool pinCommandOpensTab;

    public bool pinLinksOpenTabs;

    public bool pinsSameTab;

    public bool pinCrossDeletes;

    public bool pinSlash;

    public bool pinColours;

    public bool pinNumberGoesBack = true;

    public bool showsPinRows
    {
        get
        {
            return (listsPins && sidebar);
        }
    }

    public bool showsListedPinTiles
    {
        get
        {
            return (listedPinsTiles && showsPinRows);
        }
    }

    public bool showsPinFolders
    {
        get
        {
            return (pinFolders && showsPinRows);
        }
    }

    public bool sharesPins = true;

    public bool showsSharedPins
    {
        get
        {
            return (sharesPins && usesSpaces);
        }
    }

    public bool reusesSharedPins
    {
        get
        {
            return (pinsSameTab && showsSharedPins);
        }
    }

    public bool ai;

    public AIProvider? aiProvider;

    public Dictionary<string, string> aiModels;

    public bool showsLoadingLine;

    public bool splitView = true;

    public bool splitsOnDrop;

    public bool splitsSideBySide;

    public bool dropsOntoTabs
    {
        get
        {
            return (splitView && splitsOnDrop);
        }
    }

    public bool splitsInOneLine
    {
        get
        {
            return (dropsOntoTabs && splitsSideBySide);
        }
    }

    public bool switcherKeys = true;

    public bool handoff;

    public static readonly string updateNoteKey = "whatsnew.note";

    public bool updateNote;

    public bool commandBar;

    public bool floatingNewTab;

    public bool fieldOnWindow;

    public bool newTabFieldHigh;

    public bool fieldHidesPage;

    public bool launcher;

    public bool launcherLittle;

    public bool launcherInSearch;

    public LauncherKey? launcherKey;

    public bool recentInNewTab;

    public bool bookmarksAfterHistory;

    public bool arcTabPopup;

    public bool returnTakesTop;

    private DispatchSourceFileSystemObject? fileWatch;

    public static void tellWebKit(bool autocorrect)
    {
        UserDefaults.standard.set(autocorrect, forKey: autocorrectKey);
    }

    public static readonly string autocorrectKey = "WebAutomaticSpellingCorrectionEnabled";

    public static void tellWebKit(bool? inlinePredictions)
    {
        if ((inlinePredictions is { } __swiftOptional7))
        {
            UserDefaults.standard.set(__swiftOptional7, forKey: inlinePredictionsKey);
        }
        else
        {
            UserDefaults.standard.removeObject(forKey: inlinePredictionsKey);
        }
    }

    public static readonly string inlinePredictionsKey = "NSAutomaticInlinePredictionEnabled";
}
