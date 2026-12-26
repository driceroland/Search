// Generated from Sources/Search/Spaces.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Space(Guid id, string name, long colour, string? icon = null, bool? sharesSignIns = null, string? downloads = null, Guid? profile = null, SpaceGradient? gradient = null, SpaceStrength? strength = null)
{
    public Guid profileID
    {
        get
        {
            return (profile ?? Profile.personalID);
        }
    }

    public bool isFirst
    {
        get
        {
            return (id == Space.firstID);
        }
    }

    public static Space first()
    {
        return new Space(id: firstID, name: "Personal", colour: 0);
    }

    public string symbol
    {
        get
        {
            return (icon.flatMap((__swiftArg1_0) => (Spaces.icons.contains(__swiftArg1_0) ? __swiftArg1_0 : null)) ?? ((isFirst ? "house" : "briefcase")));
        }
    }

    public Color? tint
    {
        get
        {
            if ((gradient is { } __swiftOptional2) && __swiftOptional2.usable)
            {
                return __swiftOptional2.lead;
            }
            return (((colour > 0) && Spaces.colours.indices.contains(colour)) ? Spaces.colours[colour] : null);
        }
    }
}

internal static class Spaces
{
    public static readonly List<Color> colours = new List<Color> { new Color(red: 0.45, green: 0.47, blue: 0.52), new Color(red: 0.26, green: 0.52, blue: 0.96), new Color(red: 0.20, green: 0.66, blue: 0.45), new Color(red: 0.96, green: 0.62, blue: 0.20), new Color(red: 0.90, green: 0.33, blue: 0.40), new Color(red: 0.62, green: 0.40, blue: 0.90) };

    public static readonly double washLight = 0.07;

    public static readonly double washDark = 0.11;

    public static double? wash(long? colour, bool dark)
    {
        if (!((colour is { } __swiftOptional3) && (__swiftOptional3 > 0) && colours.indices.contains(__swiftOptional3)))
        {
            return null;
        }
        return (dark ? washDark : washLight);
    }

    private static Uri @file
    {
        get
        {
            return Store.@file("spaces.json");
        }
    }

    public static List<Space> read(Guid profile)
    {
        var saved = saved();
        var mine = read().filter((__swiftArg4_0) => (__swiftArg4_0.profileID == profile));
        if (!((!keepsOrder)(@in: saved)))
        {
            return mine;
        }
        var home = home(of: profile, or: mine.first?.id);
        return (mine.filter((__swiftArg5_0) => (__swiftArg5_0.id == home)) + mine.filter)((__swiftArg6_0) => (__swiftArg6_0.id != home));
    }

    public static Guid home(Guid of, Guid? or = null)
    {
        return (Profiles.read().first((__swiftArg8_0) => (__swiftArg8_0.id == of))?.home ?? (((of == Profile.personalID) ? Space.firstID : (or ?? Space.firstID))));
    }

    public static void write(List<Space> spaces, Guid profile)
    {
        var mine = spaces.map((space) => { var space = space; space.profile = ((profile == Profile.personalID) ? null : profile); return space; });
        write((read().filter((__swiftArg10_0) => (__swiftArg10_0.profileID != profile)) + mine));
    }

    private static Dictionary<Guid, WKWebsiteDataStore> stores = new Dictionary<Guid, WKWebsiteDataStore> {  };

    public static Guid profile(Guid of)
    {
        return (known[of]?.profileID ?? Profile.personalID);
    }

    public static WKWebsiteDataStore store(Guid @for)
    {
        if (!(ownsStore(@for)))
        {
            return Profiles.store(profile(of: @for));
        }
        return storeOfItsOwn(@for);
    }

    public static List<(Guid id, WKWebsiteDataStore store)> ownStores(Guid of)
    {
        return stores.compactMap((id, store) => { if (!((known[id]?.profileID == of) && ownsStore(id))) {     return null; } return (id, store); });
    }

    private static Dictionary<Guid, History> histories = new Dictionary<Guid, History> {  };

    public static void seedHistories()
    {
        if (!((!Store.settings.@bool)(forKey: "history.spacesSeeded")))
        {
            return;
        }
        Store.settings.set(true, forKey: "history.spacesSeeded");
        foreach (var space in read())
        {
            history(@for: space.id).takeAll(from: Profiles.history(space.profileID));
        }
    }

    public static List<History> histories(Guid of)
    {
        return (new[] { Profiles.history(of) } + read)(profile: of).filter((__swiftArg15_0) => ownsStore(__swiftArg15_0.id)).map((__swiftArg16_0) => history(@for: __swiftArg16_0.id));
    }

    public static void flushHistories()
    {
        foreach (var history in histories.values)
        {
            history.flush();
        }
    }

    private static string historyFile(Guid id)
    {
        return $"history-space-{(id.uuidString)}.json";
    }

    public static List<WKWebsiteDataStore> everyStore
    {
        get
        {
            return ((new[] { Store.websites } + Profiles.madeStores) + stores.values);
        }
    }

    public static void erase(Guid id)
    {
        if (!((id != Space.firstID)))
        {
            return;
        }
        var store = store(@for: id);
        stores[id] = null;
        eraseStore(store, id: id);
        forgetHistoryOfItsOwn(id);
    }
}

internal record struct Parked(List<Tab> tabs, Tab.ID? active, List<TabSplit> splits, List<TabGroup>? groups)
{
    public bool inferredSelection = false;

    public void setEmptySessionSelection(bool reusingPins)
    {
        active = (reusingPins ? null : ((tabs.first((__swiftArg20_0) => (__swiftArg20_0.pin == null)) ?? tabs.first))?.id);
        inferredSelection = true;
    }

    public void replaceTab(long at, Tab with)
    {
        var old = tabs[at].id;
        tabs[at] = with;
        if ((active == old))
        {
            var inferred = inferredSelection;
            active = with.id;
            inferredSelection = inferred;
        }
        foreach (var i in splits.indices)
        {
            splits[i].replace(old, with: with.id);
        }
    }

    public record struct DrawnGroup(TabGroup group, List<Tab> tabs)
    {
        public TabGroup group { get; init; } = group;
        public List<Tab> tabs { get; init; } = tabs;
        public Guid id
        {
            get
            {
                return group.id;
            }
        }
    }
}

partial class Browser
{
    public Space space
    {
        get
        {
            return (spaces.first((__swiftArg22_0) => (__swiftArg22_0.id == spaceID)) ?? spaces[0]);
        }
    }

    public SpaceLook? wash
    {
        get
        {
            return ((showsSpaces && (!makingSpace)) ? washSpace.look : null);
        }
    }

    public Space washSpace
    {
        get
        {
            return (spaceHeading.flatMap((id) => ((spaces.first((__swiftArg23_0) => (__swiftArg23_0.id == id)) ?? beyond.values.first)((__swiftArg24_0) => (__swiftArg24_0.space.id == id))?.space ?? Spaces.known[id])) ?? space);
        }
    }

    public Uri profileDownloads
    {
        get
        {
            return (Profiles.shared.profile(profileID).downloads.map((__swiftArg26_0) => new URL(fileURLWithPath: __swiftArg26_0)) ?? prefs.downloads);
        }
    }

    public List<Tab> looseRow
    {
        get
        {
            if (!(prefs.usesTabGroups))
            {
                return displayedTabs.filter((__swiftArg30_0) => (__swiftArg30_0.pin == null));
            }
            var loose = tabs(@in: null);
            var off = hiddenRowIDs;
            if (!((!off.isEmpty)))
            {
                return loose;
            }
            return loose.filter((__swiftArg31_0) => (!off.contains)(__swiftArg31_0.id));
        }
    }

    public void switchSpace(long index)
    {
        var list = everySpace;
        if (!(list.indices.contains(index)))
        {
            return;
        }
        goToSpace(list[index].id);
    }

    private void putDown(Tab displaced)
    {
        if (!((displaced.built != null) && (!displaced.asleep)))
        {
            return;
        }
        if ((floating == displaced.id))
        {
            land(covering: false);
        }
        if ((pictured == displaced.id))
        {
            unpicture();
        }
        displaced.sleep(picture: null);
    }

    public bool sharesPinPages(Guid @in)
    {
        return ((Spaces.profile(of: @in) == profileID) && (!Spaces.ownsStore)(@in));
    }

    public bool spacesWrap
    {
        get
        {
            return (((((prefs.wrapSpaces && (spaces.count > 1)) && (!makingSpace)) && (!cardComing)) && (profileBeyond((-1)) == null)) && (profileBeyond(1) == null));
        }
    }

    public long mapGap(long index, long from)
    {
        return Self.ringGap((index - from), count: spaces.count, wraps: spacesWrap);
    }

    public bool naturalSlot(long slot, long of, long from)
    {
        var gap = mapGap(of, from: from);
        return ((slot == gap) || ((((spaces.count == 2) && spacesWrap) && (slot == (-gap)))));
    }

    public long spaceIndex(long at, long step)
    {
        if (!(spacesWrap))
        {
            return (at + step);
        }
        return ((((((at + step)) % spaces.count) + spaces.count)) % spaces.count);
    }

    public void addSpace(string named, string? icon = null, bool sharesSignIns = true)
    {
        var after = afterSpaceCreated;
        afterSpaceCreated = null;
        makingSpace = false;
        var made = new Space(id: Guid.NewGuid(), name: named, colour: 0, icon: (icon ?? freeIcon), sharesSignIns: sharesSignIns, profile: ((profileID == Profile.personalID) ? null : profileID));
        spaces.append(made);
        Spaces.write(spaces, profile: profileID);
        if ((after is { } __swiftOptional39))
        {
            __swiftOptional39(made);
        }
        else
        {
            switchSpace(to: made.id);
        }
    }

    public void cancelSpaceCreation()
    {
        afterSpaceCreated = null;
        spaceFromFolder = null;
    }

    public Guid homeSpaceID
    {
        get
        {
            var home = Profiles.shared.profile(profileID).home;
            return (spaces.contains((__swiftArg49_0) => (__swiftArg49_0.id == home)) ? home : (spaces.first?.id ?? home));
        }
    }

    public bool canDeleteSpace(Guid id)
    {
        return ((spaces.count > 1) && spaces.contains)((__swiftArg50_0) => (__swiftArg50_0.id == id));
    }
}

internal record struct SpaceWash(SpaceLook? look, WashMix? mix = null) : View
{
    public SpaceLook? look { get; init; } = look;
}

internal struct SpaceDot : View
{
    public Browser browser;

    private SwipeOffset offset;

    private bool hovering = false;

    private string? named;

    private Guid? namedID;

    private List<PendingName> pending = new List<PendingName> {  };

    private long naming = 0;

    public bool names;

    private record struct PendingName(Guid id, string name)
    {
        public Guid id { get; init; } = id;
        public string name { get; init; } = name;
    }

    public static readonly double width = 26;

    private static readonly double stride = 26;

    private static readonly TimeInterval nameMin = 0.25;

    public SpaceDot(Browser browser, bool names = true)
    {
        this.browser = browser;
        this.offset = browser.spaceSwipeOffset;
        this.names = names;
    }

    private Space space
    {
        get
        {
            return browser.washSpace;
        }
    }

    private Color? tint
    {
        get
        {
            return (browser.makingSpace ? null : space.tint);
        }
    }

    private double progress
    {
        get
        {
            var page = SpaceSwipe.page(browser);
            return ((page > 0) ? (-(offset.value / page)) : 0);
        }
    }

    private record struct Icon(string id, long slot, string symbol, Color? tint)
    {
        public string id { get; init; } = id;
        public long slot { get; init; } = slot;
        public string symbol { get; init; } = symbol;
        public Color? tint { get; init; } = tint;
    }

    public static List<string> namesShown = new List<string> {  };
}

internal record struct SpaceButtons(bool vertical = false, bool squeezes = false, bool plus = true) : View
{
    public Browser browser;

    public static long count(Preferences prefs, List<Space> spaces)
    {
        return slots(shown: prefs.showsSpaceButtons, spaces: spaces.count, plus: prefs.spacePlus);
    }

    public static long count(Browser @for)
    {
        return (@for.privateWindow ? 0 : count(@for.prefs, @for.spaces));
    }

    private Guid? held;

    private double travel = 0;

    private long target = 0;

    private bool calledOff = false;

    private Any? escape;

    private static readonly double gap = 2;

    private Dictionary<Guid, double> widths = new Dictionary<Guid, double> {  };

    private static readonly string row = "spaceButtons";

    public static List<double> sizes(List<Space> @for, Guid current, bool dots, Dictionary<Guid, double> widths)
    {
        return @for.map((__swiftArg57_0) => (widths[__swiftArg57_0.id] ?? SpaceButton.slot(dot: (dots && (__swiftArg57_0.id != current)))));
    }

    private double shift(long index, long? from, List<double> sizes)
    {
        if (!((from is { } __swiftOptional58) && sizes.indices.contains(__swiftOptional58)))
        {
            return 0;
        }
        if ((index == __swiftOptional58))
        {
            return travel;
        }
        var step = (sizes[__swiftOptional58] + Self.gap);
        if ((__swiftOptional58 < target) && (index > __swiftOptional58) && (index <= target))
        {
            return (-step);
        }
        if ((__swiftOptional58 > target) && (index >= target) && (index < __swiftOptional58))
        {
            return step;
        }
        return 0;
    }

    private void stopWatching()
    {
        if ((escape is { } __swiftOptional59))
        {
            NSEvent.removeMonitor(__swiftOptional59);
        }
        escape = null;
    }
}

internal record struct NewSpaceButton(Browser browser, bool squeezes = false) : View
{
    public Browser browser { get; init; } = browser;
    private bool hovering = false;
}

private record struct SpaceButtonPress(bool snappy) : ViewModifier
{
    public bool snappy { get; init; } = snappy;
}

private record struct SpaceButtonPressStyle(bool snappy) : ButtonStyle
{
    public bool snappy { get; init; } = snappy;
}

private record struct SpaceDragName(string name) : View
{
    public string name { get; init; } = name;
}

internal record struct CarriedSpace(string name, Anchor<CGPoint> centre) : PreferenceKey
{
    public string name { get; init; } = name;
    public Anchor<CGPoint> centre { get; init; } = centre;
    public static CarriedSpace? defaultValue
    {
        get
        {
            return null;
        }
    }

    public static void reduce(CarriedSpace? value, Func<CarriedSpace?> nextValue)
    {
        value = (nextValue() ?? value);
    }
}

private record struct SpaceButton(Browser browser, Space space, long index, bool current, bool squeezes = false, long? number = null, bool dots = false, bool vertical = false, bool carried = false) : View
{
    public Browser browser { get; init; } = browser;
    public Space space { get; init; } = space;
    public long index { get; init; } = index;
    public bool current { get; init; } = current;
    private bool hovering = false;

    private bool dotted
    {
        get
        {
            return (dots && (!current));
        }
    }

    private bool dot
    {
        get
        {
            return (((dotted && (!carried)) && (!hovering)) && (number == null));
        }
    }

    private static readonly double dotSlot = 14;

    public static double slot(bool dot)
    {
        return (dot ? dotSlot : 26);
    }
}

private record struct AnchorView(TipAnchor anchor) : NSViewRepresentable
{
    public TipAnchor anchor { get; init; } = anchor;
    public Spot makeNSView(Context context)
    {
        var view = new Spot();
        anchor.view = view;
        return view;
    }

    public void updateNSView(Spot view, Context context)
    {
        anchor.view = view;
    }
}

internal static class SpaceTip
{
    public static readonly TimeInterval firstDelay = 0.6;

    public static readonly TimeInterval nextDelay = 0.05;

    public static readonly TimeInterval warm = 0.5;

    private static readonly double reach = 160;

    private static NSPanel? panel;

    private static DispatchWorkItem? waiting;

    private static DispatchWorkItem? leaving;

    private static DispatchWorkItem? retiring;

    private static Any? monitor;
}

internal sealed class SpaceTipModel : ObservableObject
{
    public enum Side
    {
        above,
        right,
        left,
    }

    public bool shown = false;

    public Guid? id;

    public string name = "";

    public double along = 0;

    public long step = 1;
}

private struct SpaceTipLayer : View
{
    public SpaceTipModel tip;
}

private struct SpaceTipLabel : View
{
    public SpaceTipModel tip;

    public static readonly double air = 8;

    private static readonly double slide = 10;
}

internal static class SpaceMenu
{
    private sealed class Action : NSObject
    {
        public readonly Action run;

        public Action(Action run)
        {
            this.run = run;
        }

        public void fire()
        {
            run();
        }
    }

    private static List<Action> actions = new List<Action> {  };

    public static void show(Browser @for)
    {
        SpaceLookPopover.anchor = NSEvent.mouseLocation;
        menu(@for: @for).popUp(positioning: null, at: NSEvent.mouseLocation, @in: null);
    }
}

internal static class Ask
{
    public static bool? testing;

    public static string? testingName;

    public static void newBookmark(string title, string address, bool invalid, Action<string, string> then)
    {
        var alert = new NSAlert();
        alert.messageText = "New Bookmark";
        if (invalid)
        {
            alert.informativeText = "Enter an address Search can open, such as https://example.com.";
        }
        var nameField = new NSTextField(frame: new NSRect(x: 0, y: 32, width: 260, height: 24));
        nameField.placeholderString = "Name (optional)";
        nameField.stringValue = title;
        nameField.setAccessibilityLabel("Name");
        var addressField = new NSTextField(frame: new NSRect(x: 0, y: 0, width: 260, height: 24));
        addressField.placeholderString = "Address";
        addressField.stringValue = address;
        addressField.setAccessibilityLabel("Address");
        var box = new NSView(frame: new NSRect(x: 0, y: 0, width: 260, height: 56));
        box.addSubview(nameField);
        box.addSubview(addressField);
        alert.accessoryView = box;
        alert.addButton(withTitle: "Save");
        alert.addButton(withTitle: "Cancel");
        alert.window.initialFirstResponder = (invalid ? addressField : nameField);
        show(alert, (ok) => { if (ok) {     then(nameField.stringValue, addressField.stringValue); } });
    }
}

partial class Browser
{
    public void forget(Guid space)
    {
        closeParkedSpace(space);
        @record.rows[space.uuidString] = null;
    }
}

internal struct SpaceFloatRequest
{
    public Guid? pending;

    public Guid? begin()
    {
        if (!((pending == null)))
        {
            return null;
        }
        var id = Guid.NewGuid();
        pending = id;
        return id;
    }

    public bool finish(Guid id)
    {
        if (!((pending == id)))
        {
            return false;
        }
        pending = null;
        return true;
    }
}
