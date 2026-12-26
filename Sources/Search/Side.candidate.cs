// Generated from Sources/Search/Side.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class HeldEdges : ObservableObject
{
    public double? side;

    public double? panel;
}

internal record struct SideBar(bool onFrame = false, double corner = 0) : View
{
    public Browser browser;

    public Preferences prefs;

    public static bool edgeLine(bool onFrame, bool onGlass, bool homeBehind, bool folded)
    {
        return ((((!onFrame) && (!onGlass))) || ((homeBehind && (!folded))));
    }

    private bool landing = false;

    private double? grabbed;

    private double? live;

    private bool onEdge = false;

    private long letGo = 0;

    private PinDrop.Crossing? crossing;

    private PinTree.Place? folderDrop;

    private PinTree.FolderPlace? folderMove;

    private RowPlacement? insertion;

    private bool arrangingRows = false;

    private (Guid id, Tab.ID member)? liftedGroup;

    private bool arrangingFolders = false;

    private double rowGap
    {
        get
        {
            return (arrangingRows ? (Self.gap + min)(6, (36 / CGFloat)(Math.Max(1, (browser.tabs.count + browser.tabGroups.count)))) : Self.gap);
        }
    }

    private double folderGap
    {
        get
        {
            return ((arrangingFolders || (folderDrop != null)) ? (Self.gap + min)(6, (14 / CGFloat)(Math.Max(1, (browser.listedPins.count + browser.pinFolders.count)))) : Self.gap);
        }
    }

    private bool? measuredFit;

    private bool fits
    {
        get
        {
            return (measuredFit ?? ((rowsHeight <= Self.windowRoom(room.height))));
        }
    }

    private bool inColumn = false;

    private double extensionRows = 0;

    private Guid? scrolledSpace;

    private sealed class Room
    {
        public double height = double.infinity;

        public double needed = 0;

        public double drawn = 0;

        public (Tab.ID? active, double height)? fitted;

        public DateTimeOffset? arrived;
    }

    private double rowHeight
    {
        get
        {
            return (titled ? Metrics.iconTile : prefs.sideRow);
        }
    }

    private bool arc
    {
        get
        {
            return prefs.usesArcSidebar;
        }
    }

    private double pinSquareSize
    {
        get
        {
            return (arc ? ((prefs.roomyTabs ? 48 : 46)) : prefs.pinSquare);
        }
    }

    private double pinGridGap
    {
        get
        {
            return (arc ? 7 : SideBar.pinGap);
        }
    }

    private double pinGridWide
    {
        get
        {
            return (arc ? Math.Max(prefs.pinSize.wide, 1.35) : prefs.pinSize.wide);
        }
    }

    private double width
    {
        get
        {
            return (live ?? prefs.columnWidth);
        }
    }

    private static readonly double gap = 2;

    private static readonly double groupInset = 4;

    public static double square(bool roomy, bool squares = true)
    {
        return ((roomy && squares) ? 44 : 34);
    }

    public static readonly double pinGap = 4;

    private bool icons
    {
        get
        {
            return (prefs.iconColumn || titled);
        }
    }

    private bool titled
    {
        get
        {
            return prefs.iconsOpened;
        }
    }

    private double laidRoom
    {
        get
        {
            return (((titled ? Metrics.iconColumn : width)) - 20);
        }
    }

    private bool strip
    {
        get
        {
            return prefs.narrowStrip;
        }
    }

    private bool stripUp
    {
        get
        {
            return (strip && prefs.doorsUp);
        }
    }

    private bool iconHelm
    {
        get
        {
            return ((((!strip) || prefs.stripHelm)) && (!prefs.toolbar));
        }
    }

    private bool bare
    {
        get
        {
            return browser.hidesPins;
        }
    }

    private bool bareFoot
    {
        get
        {
            return ((!prefs.toolbar) && ((prefs.footPuzzle || (!prefs.extensionsAtAddressShown))));
        }
    }

    private double stackedDoors
    {
        get
        {
            var counted = ((checked((double)(SideFoot.doors(prefs, browser.gauge, hanging: browser.downloadsHanging, spaces: SpaceButtons.count(@for: browser), dot: browser.showsSpaces))) * 28) + 8);
            return Math.Max(counted, (prefs.toolbar ? 0 : stackedFoot));
        }
    }

    private double stackedFoot = 0;

    private double lightsBand
    {
        get
        {
            return (browser.lightsAway ? 8 : Metrics.iconLights);
        }
    }

    private double top
    {
        get
        {
            return ((!icons) ? (Metrics.strip + ((helmBelow ? SideBar.helmRow : 0))) : ((lightsBand + ((iconHelm ? (Metrics.helmDoors(prefs) + 8) : 0))) + (((stripUp && (!bare)) ? stackedDoors : 0))));
        }
    }

    private double lights
    {
        get
        {
            return SideBar.lights(width, lightsAway: browser.lightsAway, fold: fold, prefs: prefs);
        }
    }

    private bool fold
    {
        get
        {
            return SideBar.folds(prefs, width: width, lightsAway: browser.lightsAway);
        }
    }

    private bool helmBelow
    {
        get
        {
            return ((!icons) && SideBar.helmBelow(width, lightsAway: browser.lightsAway, prefs: prefs));
        }
    }

    private bool spreadUp
    {
        get
        {
            return SideBar.spreadsUp(width, lightsAway: browser.lightsAway, fold: fold, doorsTop: doorsTop, prefs: prefs);
        }
    }

    private double rowHelm
    {
        get
        {
            return (helmBelow ? 0 : Metrics.helm(prefs));
        }
    }

    private double beyondHelm
    {
        get
        {
            return SideBar.beyondHelm(width, lightsAway: browser.lightsAway, fold: fold, prefs: prefs);
        }
    }

    private double upRoom
    {
        get
        {
            return Math.Max(SideBar.beyondHelm(prefs.columnWidth, lightsAway: browser.lightsAway, fold: SideBar.folds(prefs, width: prefs.columnWidth, lightsAway: browser.lightsAway), prefs: prefs), SideFoot.keptWidth(prefs, spaces: SpaceButtons.count(@for: browser), dot: browser.showsSpaces));
        }
    }

    private bool doorsUp
    {
        get
        {
            return SideBar.doorsUp(prefs, width: width, lightsAway: browser.lightsAway, spaces: SpaceButtons.count(@for: browser), dot: browser.showsSpaces);
        }
    }

    private bool? drawnUp;

    private bool doorsTop
    {
        get
        {
            return ((!bare) && ((drawnUp ?? doorsUp)));
        }
    }

    private bool doorsFoot
    {
        get
        {
            return (!doorsTop);
        }
    }

    private static readonly double doorsSlack = 12;

    private static readonly double footBox = (26 + 10);

    private static readonly double nameRoom = 44;

    public static readonly double stripPull = 24;

    public static (bool narrow, double? width) held(double wanted, bool narrows)
    {
        if (narrows && (wanted < Metrics.narrowLine))
        {
            return (true, null);
        }
        return (false, Math.Min(Metrics.sideMax, Math.Max(Metrics.sideMin, wanted)));
    }

    public static readonly double lightsBeside = 70;

    public static readonly double helmRow = 32;

    public static bool helmBelow(double width, bool lightsAway, Preferences prefs)
    {
        var doors = Metrics.helmDoors(prefs);
        var puzzle = topPuzzle(prefs);
        if ((lightsAway && (puzzle == 0)))
        {
            return false;
        }
        return ((doors > 0) && ((((width - 20) - doors) - puzzle) < ((lightsAway ? 0 : lightsBeside))));
    }

    public static double topPuzzle(Preferences prefs)
    {
        return (prefs.extensionsAtTopShown ? 26 : 0);
    }

    public static bool spreadsUp(double width, bool lightsAway, bool fold, bool doorsTop, Preferences prefs)
    {
        return (((((prefs.evenHelm && lightsAway) && (!prefs.toolbar)) && (!fold)) && (!doorsTop)) && helmBelow(width, lightsAway: false, prefs: prefs));
    }

    public static double rowHelmDoors(double width, bool lightsAway, Preferences prefs)
    {
        return (helmBelow(width, lightsAway: lightsAway, prefs: prefs) ? 0 : Metrics.helmDoors(prefs));
    }

    public static double beyondHelm(double width, bool lightsAway, bool fold = false, Preferences prefs)
    {
        return ((((width - 20) - lights)(width, lightsAway: lightsAway, fold: fold, prefs: prefs) - foldDoor)(fold) - ((helmBelow(width, lightsAway: lightsAway, prefs: prefs) ? 0 : Metrics.helm(prefs))));
    }

    public static double lights(double width, bool lightsAway, bool fold, Preferences prefs)
    {
        return (lightsAway ? 0 : Math.Max(0, Math.Min(Metrics.sideLights, ((((width - 20) - rowHelmDoors)(width, lightsAway: lightsAway, prefs: prefs) - topPuzzle)(prefs) - foldDoor)(fold))));
    }

    public static bool folds(Preferences prefs, double width, bool lightsAway)
    {
        if (!(prefs.foldButton))
        {
            return false;
        }
        var room = ((((width - 20) - rowHelmDoors)(width, lightsAway: lightsAway, prefs: prefs) - topPuzzle)(prefs) - foldDoor)(true);
        return (lightsAway ? (room >= 0) : (room >= Metrics.sideLightsLeast));
    }

    public static double foldDoor(bool shown)
    {
        return (shown ? (26 + 4) : 0);
    }

    public static bool doorsUp(Preferences prefs, double width, bool lightsAway, long spaces = 0, bool dot = true)
    {
        return (((((prefs.doorsUp && prefs.sidebar) && (!prefs.iconColumn)) && (!prefs.iconsOpened)) && (!helmBelow)(width, lightsAway: lightsAway, prefs: prefs)) && (beyondHelm(width, lightsAway: lightsAway, fold: folds(prefs, width: width, lightsAway: lightsAway), prefs: prefs) >= SideFoot.keptWidth(prefs, spaces: spaces, dot: dot)));
    }

    private long spaceAt
    {
        get
        {
            return (browser.makingSpace ? browser.spaces.count : ((browser.spaces.firstIndex((__swiftArg1_0) => (__swiftArg1_0.id == browser.spaceID)) ?? 0)));
        }
    }

    public record struct MapPage(string id, long index, long slot)
    {
        public string id { get; init; } = id;
        public long index { get; init; } = index;
        public long slot { get; init; } = slot;
    }

    public static List<MapPage> mapPages(List<Guid> spaces, bool wraps, long at, Func<long, long> slot)
    {
        var pages = spaces.indices.map((__swiftArg2_0) => new MapPage(id: spaces[__swiftArg2_0].uuidString, index: __swiftArg2_0, slot: slot(__swiftArg2_0)));
        if ((spaces.count == 2) && wraps && spaces.indices.contains(at))
        {
            var other = pages[(1 - at)];
            pages.append(new MapPage(id: (other.id + "-round"), index: other.index, slot: (-other.slot)));
        }
        return pages;
    }

    private Parked mapRow(Guid space)
    {
        return ((space == browser.spaceID) ? new Parked(tabs: browser.tabs, active: browser.activeID, splits: browser.splits, groups: browser.tabGroups) : browser.arrivingRow(space));
    }

    public static Dictionary<string, double> measured = new Dictionary<string, double> {  };

    public static Dictionary<Guid, CGRect> liveRows = new Dictionary<Guid, CGRect> {  };

    public static CGRect? newTabRow;

    public static CGRect? namingRow;

    public static Dictionary<string, double> window = new Dictionary<string, double> {  };

    public static List<List<Any>> drawnPinLines = new List<List<Any>> {  };

    public static Dictionary<Guid, CGRect> drawnPinFrames = new Dictionary<Guid, CGRect> {  };

    public static double? drawnPinTop;

    private record struct PreviewLine(AnyHashable id, Kind kind, double y, double height, double after, bool front, double inset = 0)
    {
        public AnyHashable id { get; init; } = id;
        public Kind kind { get; init; } = kind;
        public double y { get; init; } = y;
        public double height { get; init; } = height;
        public bool front { get; init; } = front;
        public double bottom
        {
            get
            {
                return ((y + height) + inset);
            }
        }
    }

    private record struct PreviewTint(Guid id, long colour, double top, double bottom)
    {
        public Guid id { get; init; } = id;
        public long colour { get; init; } = colour;
        public double top { get; init; } = top;
        public double bottom { get; init; } = bottom;
    }

    private bool showsMarks
    {
        get
        {
            return ((prefs.sideBookmarks && (!browser.bookmarks.isEmpty)) && (!bare));
        }
    }

    private double marksHeight
    {
        get
        {
            if (!(showsMarks))
            {
                return 0;
            }
            var lines = SideBookmarks.lines(browser.bookmarks.roots, tiles: SideBookmarks.tiles(prefs, compact: icons), room: (width - 20), row: rowHeight, open: SideBookmarks.open(browser.bookmarks, compact: icons));
            return SideBookmarks.height(lines.count, row: rowHeight, lined: marksLined);
        }
    }

    private bool marksLined
    {
        get
        {
            var between = (((prefs.showsPinRows && (((!browser.listedPins.isEmpty) || browser.showsPinFolderRows)))) || ((prefs.usesTabGroups && (!browser.tabGroups.isEmpty))));
            return (between || (!showsLine)(kept: keptCount, listed: browser.listedPins.count, loose: looseTabs.filter((__swiftArg4_0) => (!__swiftArg4_0.isBlank)).count));
        }
    }

    private Tab? titledPair(TabSplit? pair, List<Tab> pages, Tab.ID? activeID)
    {
        if (!(titled && (pair != null) && (pages.count >= 2)))
        {
            return null;
        }
        return (pages.first((__swiftArg8_0) => (__swiftArg8_0.id == activeID)) ?? pages.first);
    }

    private List<Tab> pinnedTabs
    {
        get
        {
            return browser.squarePins;
        }
    }

    private List<Tab> looseTabs
    {
        get
        {
            return browser.looseRow;
        }
    }

    private bool showsLine(long kept, long listed, long loose)
    {
        return ((prefs.showsPinRows && (kept > 0)) && ((listed + loose) > 0));
    }

    private long keptCount
    {
        get
        {
            return ((browser.squarePins.count + browser.listedPins.count) + ((prefs.usesTabGroups ? browser.tabGroups.count : 0)));
        }
    }

    private List<CGRect> pinCells(long count)
    {
        return SideBar.pinCells(count, room: laidRoom, square: pinSquareSize, gap: pinGridGap, wide: pinGridWide);
    }

    private List<CGRect> listedCells(long count)
    {
        return SideBar.pinCells(count, room: laidRoom, square: SideBar.listedSquare(prefs.pinSquare), uniform: true);
    }

    public static double listedSquare(double square)
    {
        return ((square * 0.8)).rounded();
    }

    private View listed
    {
        get
        {
            if (browser.showsPinFolderRows)
            {
                foldered;
            }
            else
            {
                flatListed;
            }
        }
    }

    private PinTree.Place? folderPlace(Guid @for, double y)
    {
        var measured = measuredPinLines();
        return PinTree.place(y: y, lines: measured.lines, folders: measured.folders, carrying: @for);
    }

    private bool folderMoveCross(PinFolder folder, CGPoint point)
    {
        if (!(((point.x >= 0) && (point.x <= (width - 20)))))
        {
            folderMove = null;
            return true;
        }
        var measured = measuredPinLines();
        var place = PinTree.folderPlace(y: point.y, lines: measured.lines, folders: browser.pinFolders, pinFolder: measured.folders, carrying: folder.id);
        if ((folderMove != place))
        {
            withAnimation(Motion.settle, () => { folderMove = place; });
        }
        return true;
    }

    private bool folderMoveLand(PinFolder folder, CGPoint? point)
    {
        var place = folderMove;
        if ((folderMove != null))
        {
            withAnimation(Motion.settle, () => { folderMove = null; });
        }
        if (!((point != null) && (place is { } __swiftOptional17)))
        {
            return true;
        }
        withAnimation(Motion.settle, () => browser.movePinFolder(folder.id, to: __swiftOptional17));
        return true;
    }

    private void showFolderDrop(PinTree.Place? place)
    {
        if ((folderDrop != place))
        {
            withAnimation(Motion.settle, () => { folderDrop = place; });
        }
    }

    private bool folderLand(Tab tab, CGPoint? point)
    {
        var place = folderDrop;
        showFolderDrop(null);
        if (land(tab, point))
        {
            return true;
        }
        if (!((point != null) && (place is { } __swiftOptional20)))
        {
            return false;
        }
        withAnimation(Motion.settle, () => browser.movePin(tab, to: __swiftOptional20));
        return true;
    }

    private View flatListed
    {
        get
        {
            if (prefs.showsListedPinTiles)
            {
                tiledListed;
            }
            else
            {
                rowListed;
            }
        }
    }

    private record struct ColumnPlan(List<Unit> units, double total, List<double> steps, double looseTop)
    {
        public record struct Unit(AnyHashable id, Kind kind, double y, double height, List<(double, double)> bands)
        {
            public AnyHashable id { get; init; } = id;
            public Kind kind { get; init; } = kind;
            public double y { get; init; } = y;
            public double height { get; init; } = height;
        }
    }

    public static double windowRoom(double height)
    {
        return ((height.isFinite && (height > 100)) ? height : 1200);
    }

    private static readonly long stepsPerRoom = 6;

    public static double windowStep(double room)
    {
        return (room / CGFloat)(stepsPerRoom);
    }

    public static readonly string activeMark = "column-active-mark";

    public static readonly string namingMark = "column-naming-mark";

    private GroupDropTarget? destination(Tab tab, CGPoint at)
    {
        if (!(prefs.usesTabGroups && (tab.pin == null)))
        {
            return null;
        }
        return GroupDropFrames.resolve(at, frames: dropFrames().groups, groups: browser.tabGroups, excluding: tab.id, vertical: true);
    }

    private void holdRows(bool held)
    {
        withAnimation(Motion.settle, () => { arrangingRows = ((held && prefs.usesTabGroups) && (!browser.tabGroups.isEmpty)); });
    }

    private void holdGroup(TabGroup group, bool held, Tab.ID member)
    {
        liftedGroup = (held ? (group.id, member) : null);
        holdRows(held);
    }

    private void holdFolders(bool held)
    {
        withAnimation(Motion.settle, () => { arrangingFolders = held; });
    }

    private LooseDrop? leaving(Tab tab, CGPoint at)
    {
        if (!(prefs.usesTabGroups && (tab.pin == null)))
        {
            return null;
        }
        var drawn = dropFrames();
        return GroupDropFrames.leaving(at, frames: drawn.groups, loose: drawn.loose, groups: browser.tabGroups, source: tab.id, vertical: true);
    }

    private void scroll(ScrollViewProxy proxy, Tab.ID to, UnitPoint? anchor = null)
    {
        if ((to == (browser.activeSplit?.left ?? browser.activeID)) && (activeRect(columnPlan()) != null))
        {
            proxy.scrollTo(SideBar.activeMark, anchor: anchor);
        }
        else
        {
            proxy.scrollTo(to, anchor: anchor);
        }
    }

    public struct GroupWindow
    {
        public static bool needed(double height, double room)
        {
            var scroll = ((2 * room) + SideBar.windowStep)(room);
            var neighbours = (2 * room);
            return (height > (scroll + neighbours));
        }

        public List<(long index, double above)> slots = new List<(long index, double above)> {  };

        public double trailing = 0;

        public double bottom(double gap, bool ghost)
        {
            if (ghost)
            {
                return 0;
            }
            return (slots.isEmpty ? Math.Max(0, (trailing - gap)) : trailing);
        }
    }

    private double groupBottomInset(TabGroup group, bool hasRows)
    {
        return ((hasRows && prefs.showsGroupColourBelowTabs) ? groupRowInset(group) : 0);
    }

    private enum From
    {
        pins,
        listed,
        rows,
    }

    private double ghostHeight(Tab tab)
    {
        return (((!prefs.splitsInOneLine) && (browser.split(@for: tab) != null)) ? (rowHeight * 2) : rowHeight);
    }

    private Tab? crossingTab
    {
        get
        {
            return crossing.flatMap((crossing) => browser.tabs.first((__swiftArg29_0) => (__swiftArg29_0.id == crossing.tab)));
        }
    }

    private bool carriedPin
    {
        get
        {
            if (!((crossing is { } __swiftOptional30) && (ghostSquare == null)))
            {
                return false;
            }
            return (browser.tabs.first((__swiftArg31_0) => (__swiftArg31_0.id == __swiftOptional30.tab)).map((__swiftArg32_0) => ((__swiftArg32_0.pin != null) && (!browser.pinnedAsRow)(__swiftArg32_0))) ?? false);
        }
    }

    private double footHeight
    {
        get
        {
            if (bare)
            {
                return (((!bareFoot) ? 10 : icons) ? stackedFoot : SideBar.footBox);
            }
            if (((!doorsFoot) || stripUp))
            {
                return 10;
            }
            return (icons ? stackedDoors : SideBar.footBox);
        }
    }

    private static readonly double playerGap = 4;

    private double agentCards
    {
        get
        {
            return agents.shown(@in: browser).reduce(0, (__swiftArg35_0, __swiftArg35_1) => ((__swiftArg35_0 + AgentStatus.cardHeight)(row: rowHeight, auto: __swiftArg35_1.auto) + SideBar.playerGap));
        }
    }

    private bool updateHere
    {
        get
        {
            return (UpdateNotice.shown(updater, prefs) != null);
        }
    }

    private bool spotifyHere
    {
        get
        {
            return spotify.shows(@in: prefs);
        }
    }

    private bool agentHere
    {
        get
        {
            return (!agents.shown)(@in: browser).isEmpty;
        }
    }
}

private record struct SideFoot(bool vertical, bool up, bool live, double width, bool bare) : View
{
    public double width { get; init; } = width;
    public Browser browser;

    public Preferences prefs;

    public FetchGauge gauge;

    public static long doors(Preferences prefs, FetchGauge gauge, bool hanging = false, long spaces = 0, bool dot = true)
    {
        var kept = spaces;
        if (prefs.footPuzzle)
        {
            kept += 1;
        }
        if ((!prefs.hidesBookmarksDoor))
        {
            kept += 1;
        }
        if (((dot && prefs.usesSpaces) && (!prefs.showsSpaceButtons)))
        {
            kept += 1;
        }
        if ((dot && prefs.showsSpreadDoor))
        {
            kept += 1;
        }
        if (prefs.showsProfileDoor)
        {
            kept += 1;
        }
        if (FetchDoor.shows(gauge, prefs, hanging: hanging))
        {
            kept += 1;
        }
        return kept;
    }

    public static double keptWidth(Preferences prefs, long spaces = 0, bool dot = true)
    {
        var kept = (1 + spaces);
        if (prefs.footPuzzle)
        {
            kept += 1;
        }
        if ((!prefs.hidesBookmarksDoor))
        {
            kept += 1;
        }
        if (((dot && prefs.usesSpaces) && (!prefs.showsSpaceButtons)))
        {
            kept += 1;
        }
        if (prefs.showsProfileDoor)
        {
            kept += 1;
        }
        return ((checked((double)(kept)) * ((26 + 2))) - 2);
    }

    private bool plusShown
    {
        get
        {
            return ((buttonsShown && prefs.spacePlus) && (SpaceButtons.count(@for: browser) > 0));
        }
    }

    private bool buttonsShown
    {
        get
        {
            if (!(prefs.showsSpaceButtons))
            {
                return false;
            }
            if (!((!vertical) && (!up)))
            {
                return true;
            }
            var spaces = SpaceButtons.count(@for: browser);
            if (!((spaces > 0)))
            {
                return true;
            }
            long doors = 0;
            if (puzzleDrawn)
            {
                doors += 1;
            }
            if ((!prefs.hidesBookmarksDoor))
            {
                doors += 1;
            }
            if ((browser.showsSpaces && prefs.showsSpreadDoor))
            {
                doors += 1;
            }
            if (prefs.showsProfileDoor)
            {
                doors += 1;
            }
            if (FetchDoor.shows(gauge, prefs, hanging: browser.downloadsHanging))
            {
                doors += 1;
            }
            return (((((checked((double)(doors)) * ((26 + 2))) + CGFloat)(spaces) * ((20 + 2))) - 2) <= (width - (2 * 10)));
        }
    }
}

internal record struct PinGrid(List<CGRect> cells) : Layout
{
    public List<CGRect> cells { get; init; } = cells;
}

internal static class LivePill
{
    public static string id(Browser browser)
    {
        return $"live-{(browser.spaceID.uuidString)}";
    }
}

internal struct LiveMatch : ViewModifier
{
    public readonly string id;

    public readonly Namespace.ID space;

    public readonly AnyHashable? tab;

    public readonly bool reading;

    public LiveMatch(string id, Namespace.ID @in, AnyHashable? tab = null, bool reading = false)
    {
        this.reading = reading;
        this.id = id;
        this.space = @in;
        this.tab = tab;
    }
}

internal record struct PinBorder(NSImage? icon, double scale, bool hovering = false) : View
{
    public NSImage? icon { get; init; } = icon;
    public double scale { get; init; } = scale;
    public View body
    {
        get
        {
            if ((icon is { } __swiftOptional37))
            {
                new Colours(icon: __swiftOptional37, border: IconBackdrop.entry(@for: __swiftOptional37), scale: scale, hovering: hovering);
            }
            else
            {
                Self.grey(scale, hovering, corner: corner);
            }
        }
    }

    private record struct Colours(NSImage icon, double scale, bool hovering) : View
    {
        public NSImage icon { get; init; } = icon;
        public double scale { get; init; } = scale;
        public bool hovering { get; init; } = hovering;
        public IconBackdrop.Border border;
    }
}

internal record struct PinRing(NSImage? icon, double radius, double line = 1) : View
{
    public NSImage? icon { get; init; } = icon;
    public double radius { get; init; } = radius;
    public View body
    {
        get
        {
            if ((icon is { } __swiftOptional39))
            {
                new Colours(icon: __swiftOptional39, border: IconBackdrop.entry(@for: __swiftOptional39), radius: radius, line: line);
            }
            else
            {
                Self.grey(radius, line);
            }
        }
    }

    private record struct Colours(NSImage icon, double radius, double line) : View
    {
        public NSImage icon { get; init; } = icon;
        public double radius { get; init; } = radius;
        public double line { get; init; } = line;
        public IconBackdrop.Border border;
    }
}

internal record struct KeptAwakeMark(NSImage? icon, double size, bool shown) : ViewModifier
{
    public NSImage? icon { get; init; } = icon;
    public double size { get; init; } = size;
    public bool shown { get; init; } = shown;
}

private record struct PinSquare : View
{
    public readonly Browser browser;

    public Preferences prefs;

    public Tab tab;

    public Navigation nav;

    public readonly bool live;

    public readonly Namespace.ID pill;

    public double width = 34;

    public double height = 34;

    public bool titled = false;

    private readonly bool lettering;

    private readonly bool selected;

    private readonly bool pickedAmongOthers;

    private readonly Tab? peek;

    private readonly (TabSplit split, List<Tab> tabs)? pair;

    private bool hovering = false;

    private bool selectedOnPress = false;

    private double scale
    {
        get
        {
            return Math.Min(width, height);
        }
    }

    private double iconSize
    {
        get
        {
            return (arc ? Math.Min(((scale * 19) / 34), 21) : ((scale * 16) / 34));
        }
    }

    private double tileRadius
    {
        get
        {
            return (arc ? 12 : (scale * corner));
        }
    }

    private bool colours
    {
        get
        {
            return ((prefs.pinColours && (!prefs.iconColumn)) && (!prefs.iconsOpened));
        }
    }

    private bool glass
    {
        get
        {
            return LiquidTab.glassOnPin(liquid: liquid, pins: prefs.liquidPins, colours: colours);
        }
    }

    private Color pinLetter
    {
        get
        {
            if ((live || prefs.highContrastText))
            {
                return Palette.ink;
            }
            return (hovering ? Palette.ink.opacity(0.7) : greys.muted);
        }
    }

    private bool dimmed
    {
        get
        {
            return (tab.looksAsleep && (!colours));
        }
    }

    private bool keptAwake
    {
        get
        {
            return ((prefs.ringsKeptAwakeTabs && (!tab.asleep)) && browser.keepsAwake(tab));
        }
    }
}

private record struct PairSquareIcons(TabSplit split, List<Tab> tabs, double scale, bool dim, bool contrast) : View
{
    public TabSplit split { get; init; } = split;
    public List<Tab> tabs { get; init; } = tabs;
    public double scale { get; init; } = scale;
    public bool dim { get; init; } = dim;
    public bool contrast { get; init; } = contrast;
    private TabSplit even
    {
        get
        {
            var even = split;
            even.makeEven();
            return even;
        }
    }
}

private record struct PairSquareIcon(double size, bool dim, bool contrast) : View
{
    public double size { get; init; } = size;
    public bool dim { get; init; } = dim;
    public bool contrast { get; init; } = contrast;
    public Tab tab;

    public View body
    {
        get
        {
            return new Mark(icon: tab.icon, letter: (tab.pin ?? tab.monogram), size: size, dim: (dim || tab.looksAsleep), contrast: contrast, backdrop: true);
        }
    }
}

private record struct LooseRow(long id, long index, Tab tab)
{
    public long id { get; init; } = id;
    public long index { get; init; } = index;
    public Tab tab { get; init; } = tab;
}

internal static class RowCross
{
    public static string symbol(bool pinned, bool deletes)
    {
        return ((pinned && (!deletes)) ? "minus" : "xmark");
    }

    public static bool shows(bool pinned, bool asleep, bool deletes)
    {
        return (((!pinned) || (!asleep)) || deletes);
    }
}

private record struct SideRow : View
{
    public readonly Browser browser;

    public Preferences prefs;

    public Tab tab;

    public Navigation nav;

    public readonly bool live;

    public readonly Namespace.ID pill;

    public readonly Action close;

    public bool interactive = true;

    private readonly bool editing;

    private readonly bool selected;

    private readonly bool pickedAmongOthers;

    private readonly Tab? peek;

    private readonly long refusals;

    private readonly bool grouped;

    private readonly bool compact;

    private readonly bool titled;

    public SideRow(Browser browser, Preferences prefs, Tab tab, bool live, Namespace.ID pill, Action close, bool interactive = true, bool? grouped = null, bool compact = false, bool titled = false)
    {
        this.browser = browser;
        this.prefs = prefs;
        this.tab = tab;
        nav = tab.nav;
        this.live = live;
        this.pill = pill;
        this.close = close;
        this.interactive = interactive;
        this.compact = compact;
        this.titled = titled;
        editing = (interactive && (browser.editingTab == tab.id));
        selected = browser.selectedTabIDs.contains(tab.id);
        pickedAmongOthers = browser.isPickedAmongOthers(tab);
        peek = browser.peekPage(@for: tab);
        refusals = browser.refusals;
        this.grouped = (prefs.usesTabGroups && ((grouped ?? ((browser.group(of: tab) != null)))));
    }

    private bool hovering = false;

    private bool selectedOnPress = false;

    private double shake = 0;

    private bool pressed = false;

    private string? memory;

    private bool status
    {
        get
        {
            return ((!editing) && nav.loading);
        }
    }

    private bool peeking
    {
        get
        {
            return ((!editing) && (peek != null));
        }
    }

    private AtRest? rest
    {
        get
        {
            return ((live && (!editing)) ? AtRest.said(tab.restAddress, always: prefs.showsAddress) : null);
        }
    }

    private bool atRest
    {
        get
        {
            return (rest != null);
        }
    }

    private bool closable
    {
        get
        {
            return RowCross.shows(pinned: (tab.pin != null), asleep: tab.asleep, deletes: prefs.pinCrossDeletes);
        }
    }

    private static readonly double crossFade = 16;

    private static readonly double crossEnd = 26;

    private bool deletes
    {
        get
        {
            return ((tab.pin != null) && prefs.pinCrossDeletes);
        }
    }

    private bool putAway
    {
        get
        {
            return (((grouped && tab.asleep) && (!live)) && (!hovering));
        }
    }

    private bool dim
    {
        get
        {
            return ((((prefs.dimsSleepingTabs && tab.looksAsleep) && (!live)) && (!hovering)) && (!putAway));
        }
    }

    private bool keptAwake
    {
        get
        {
            return ((prefs.ringsKeptAwakeTabs && (!tab.asleep)) && browser.keepsAwake(tab));
        }
    }

    private bool isArc
    {
        get
        {
            return (arcEnv || prefs.usesArcSidebar);
        }
    }

    private double rowCorner
    {
        get
        {
            return (isArc ? 10 : 9);
        }
    }

    private double markSize
    {
        get
        {
            return (isArc ? ((prefs.roomyTabs ? 18 : 16)) : ((prefs.roomyTabs ? 17 : 15)));
        }
    }

    private void hover(bool over)
    {
        hovering = over;
        if (interactive && (!editing) && ((tab.pin != null) || prefs.tabPreviews))
        {
            PinPreview.hover(over, tab: tab, @in: browser);
        }
    }

    private Color ink
    {
        get
        {
            if ((live || prefs.highContrastText))
            {
                return Palette.ink;
            }
            if (isArc)
            {
                return (hovering ? Palette.ink.opacity(0.92) : Palette.ink.opacity(0.76));
            }
            return (hovering ? Palette.ink.opacity(0.7) : greys.muted);
        }
    }

    private Color colour
    {
        get
        {
            return (putAway ? ink.opacity(0.45) : ink);
        }
    }
}

internal record struct Quiet(string icon, string title, double height, double size, bool centred, bool arc, Action act) : View
{
    public string icon { get; init; } = icon;
    public string title { get; init; } = title;
    public Action act { get; init; } = act;
    private bool hovering = false;
}

internal record struct KeepLine(bool clears, bool arc, Action act) : View
{
    public bool clears { get; init; } = clears;
    public Action act { get; init; } = act;
    public static readonly double height = 18;

    public static long drawn = 0;

    private bool hovering = false;
}

internal record struct SpaceHeading(Space space, double size, bool arc = false, Action<Guid>? convert = null) : View
{
    public Space space { get; init; } = space;
    public double size { get; init; } = size;
    public static readonly double height = 28;
}

internal struct Speaker : View
{
    public Speaker() { }

    public Tab tab;

    private bool hovering = false;
}

internal record struct Door(string icon, bool on, string help, string? shortcut, Func<NSMenu?>? held, Action? alternate, double nudge, Action act) : View
{
    public string icon { get; init; } = icon;
    public Action act { get; init; } = act;
    private bool hovering = false;

    private bool opened = false;
}

internal record struct RightClick(Func<NSMenu?>? menu = null, Action? alternate = null) : NSViewRepresentable
{
    public Catcher makeNSView(Context context)
    {
        return new Catcher();
    }

    public void updateNSView(Catcher view, Context context)
    {
        view.pages = menu;
        view.alternate = alternate;
    }

    public sealed class Catcher : NSView
    {
        public Func<NSMenu?>? pages;

        public Action? alternate;
    }
}

internal record struct PinCarried(long index, List<CGRect> cells, Func<CGPoint, bool>? cross, Func<CGPoint?, bool>? land, bool button, Action<long> move) : ViewModifier
{
    public long index { get; init; } = index;
    public List<CGRect> cells { get; init; } = cells;
    public Action<long> move { get; init; } = move;
    private bool held = false;

    private long from = 0;

    private CGSize travel = CGSize.zero;

    private bool carrying = false;

    public static long target(CGSize travel, long from, List<CGRect> cells)
    {
        if (!(cells.indices.contains(from)))
        {
            return 0;
        }
        var start = cells[from];
        var point = new CGPoint(x: (start.midX + travel.width), y: (start.midY + travel.height));
        double distance(CGRect cell)
        {
            return hypot((cell.midX - point.x), (cell.midY - point.y));
        }
        return (cells.indices.min((__swiftArg44_0, __swiftArg44_1) => (distance(cells[__swiftArg44_0]) < distance(cells[__swiftArg44_1]))) ?? from);
    }
}

private record struct EndInset(double bottom) : ViewModifier, Animatable
{
}

private record struct FootClip(double headroom) : Shape
{
    public Path path(CGRect @in)
    {
        return new Path(new CGRect(x: @in.minX, y: (@in.minY - headroom), width: @in.width, height: (@in.height + headroom)));
    }
}

private record struct Rise(double y) : GeometryEffect
{
    public ProjectionTransform effectValue(CGSize size)
    {
        return new ProjectionTransform(new CGAffineTransform(translationX: 0, y: y));
    }
}

internal record struct FoldDoor(bool right) : View
{
    public bool right { get; init; } = right;
    public Browser browser;
}

internal record struct SharedRow(List<Guid?> pins, List<CGRect> cells)
{
    public List<Guid?> pins { get; init; } = pins;
    public List<CGRect> cells { get; init; } = cells;
}

internal record struct SwipeHeld(double by, long before, long after)
{
    public double by { get; init; } = by;
    public long before { get; init; } = before;
    public long after { get; init; } = after;
}

internal record struct SwipeHold(SwipeHeld held, long index, double page) : ViewModifier
{
    public SwipeHeld held { get; init; } = held;
    public long index { get; init; } = index;
    public double page { get; init; } = page;
    public SwipeOffset offset;
}
