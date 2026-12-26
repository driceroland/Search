// Generated from Sources/Search/TabBar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct TabBar : View
{
    public TabBar() { }

    private double lights
    {
        get
        {
            return (browser.lightsAway ? 12 : Metrics.lights);
        }
    }

    public Browser browser;

    public static readonly double band = 30;

    private bool landing = false;

    private Dictionary<Guid, GroupDropFrame> groupFrames = new Dictionary<Guid, GroupDropFrame> {  };

    private RowPlacement? insertion;

    private bool carrying = false;

    private double runGap
    {
        get
        {
            return (carrying ? (Metrics.tabGap + min)(4, (24 / CGFloat)(Math.Max(1, (browser.tabs.count + browser.tabGroups.count)))) : Metrics.tabGap);
        }
    }

    private bool nearby = false;

    private bool plussed = false;

    private double leading
    {
        get
        {
            return (((((browser.prefs.navigationLeft && (browser.prefs.helmDoors > 0)) ? ((Metrics.helm(browser.prefs) - 8) + Metrics.tabGap) : 0)) + ((browser.prefs.showsProfileDoor ? (ProfileBadge.width + Metrics.tabGap) : 0))) + ((browser.prefs.addressLine ? ((browser.prefs.addressWidth.width + AddressLine.after) + Metrics.tabGap) : 0)));
        }
    }

    private double unaccounted = 0;

    private double doors = 0;

    private Guid? revealedSpace;

    private double? held;

    private long holding = 0;

    private bool making
    {
        get
        {
            return (browser.prefs.usesSpaces && browser.makingSpace);
        }
    }

    private long spaceAt
    {
        get
        {
            return (browser.makingSpace ? browser.spaces.count : ((browser.spaces.firstIndex((__swiftArg1_0) => (__swiftArg1_0.id == browser.spaceID)) ?? 0)));
        }
    }

    private GroupDropTarget? destination(Tab tab, CGPoint at)
    {
        if (!(browser.prefs.usesTabGroups && (tab.pin == null)))
        {
            return null;
        }
        return GroupDropFrames.resolve(at, frames: groupFrames, groups: browser.tabGroups, excluding: tab.id, vertical: false);
    }

    private record struct Measures(double each, double room, double content)
    {
        public double each { get; init; } = each;
        public double room { get; init; } = room;
        public double content { get; init; } = content;
        public double run
        {
            get
            {
                return Math.Min(content, room);
            }
        }

        public bool overflowing
        {
            get
            {
                return (content > (room + 0.5));
            }
        }
    }

    public static double laidOut = 0;

    public static Dictionary<Guid, GroupBand.Drawn> drawnBands = new Dictionary<Guid, GroupBand.Drawn> {  };

    public static Dictionary<Guid, CGRect> drawnItems = new Dictionary<Guid, CGRect> {  };

    public static Dictionary<string, DrawnTitle> drawnTitles = new Dictionary<string, DrawnTitle> {  };

    public record struct DrawnTitle(string text, double size, bool medium = false, bool middle = false, bool shown = true, double width = 0);

    public static double runShown = 0;

    public static bool scrolls = false;

    public static bool showsPinLine(List<Tab> tabs, long groups = 0)
    {
        return (tabs.contains((__swiftArg9_0) => (__swiftArg9_0.pin != null)) && (((groups > 0) || tabs.contains)((__swiftArg10_0) => (__swiftArg10_0.pin == null))));
    }

    private double bandAir
    {
        get
        {
            if (!(browser.prefs.usesTabGroups))
            {
                return 0;
            }
            var loose = browser.drawnTabs.contains((__swiftArg11_0) => ((__swiftArg11_0.pin == null) && (browser.group(of: __swiftArg11_0) == null)));
            return (checked((double)(GroupBand.spaced(browser.tabGroups, looseAfter: loose).count)) * (((GroupBand.Air.space + runGap) - Metrics.tabGap)));
        }
    }

    private bool pinLine
    {
        get
        {
            return TabBar.showsPinLine(browser.drawnTabs, groups: (browser.prefs.usesTabGroups ? browser.tabGroups.count : 0));
        }
    }

    private bool overflowing(double @in)
    {
        return measures(@in: @in).overflowing;
    }

    private double room(double @in)
    {
        var far = (((doors > 0) || browser.prefs.navigationLeft) ? doors : (Metrics.helm(browser.prefs) + 26));
        return Math.Max(0, ((((((((@in - lights) - dot) - leading) - 12) - Metrics.plusWidth) - Metrics.tabRowHold) - far) - (3 * Metrics.tabGap)));
    }

    private double dot
    {
        get
        {
            return ((browser.showsSpaces && (!browser.prefs.showsSpaceButtons)) ? (SpaceDot.width + Metrics.tabGap) : 0);
        }
    }

    private double width(double @in, List<Tab> tabs, List<TabSplit> splits, double gap = Metrics.tabGap)
    {
        var pinned = checked((double)(tabs.filter((__swiftArg14_0) => (__swiftArg14_0.pin != null)).count));
        var looseTabs = tabs.filter((__swiftArg15_0) => (__swiftArg15_0.pin == null));
        var loose = checked((double)(looseTabs.count));
        if (!((loose > 0)))
        {
            return Metrics.tabWidth;
        }
        var extra = pairWidthExtra(@in: looseTabs, @base: Metrics.tabMinWidth, splits: splits);
        var spent = (((((pinned * Metrics.pinWidth) + extra) + CGFloat)(Math.Max(0, (tabs.count - 1))) * gap) + ((TabBar.showsPinLine(tabs) ? (PinLine.width + gap) : 0)));
        return Math.Max(Metrics.tabMinWidth, Math.Min(Metrics.tabWidth, (((room(@in: @in) - spent)) / loose)));
    }

    private List<Tab> rowTabs(List<Tab> tabs, List<TabSplit> splits)
    {
        if (!(browser.prefs.splitView))
        {
            return tabs;
        }
        var later = new Set(splits.flatMap((__swiftArg16_0) => __swiftArg16_0.tabs.dropFirst()));
        return tabs.filter((__swiftArg17_0) => (!later.contains)(__swiftArg17_0.id));
    }

    private double splitItemWidth(double @base, long pages = 2)
    {
        var more = checked((double)(Math.Max(0, (pages - 2))));
        return Math.Min((210 + (90 * more)), Math.Max((136 + (60 * more)), (@base * ((1.55 + (0.65 * more))))));
    }
}

private record struct RecordsItem(Guid id) : ViewModifier
{
    public Guid id { get; init; } = id;
}

internal struct PinLine : View
{
    public static readonly double width = 1;

    public static readonly double space = (PinLine.width + Metrics.tabGap);
}

internal record struct Helm(bool vertical = false, Tab? tab = null, bool spread = false) : View
{
    public static readonly double dimmed = 0.5;

    public Browser browser;

    private record struct Wheel(bool vertical = false, bool spread = false) : View
    {
        public Browser browser;

        public Tab tab;

        public Navigation nav;

        private void front()
        {
            if ((browser.activeID != tab.id))
            {
                browser.focusPane(tab);
            }
        }
    }
}

internal static class Rewind
{
    public record struct Spot(Tab tab, bool back) : NSViewRepresentable
    {
        public Tab tab { get; init; } = tab;
        public bool back { get; init; } = back;
        public SpotView makeNSView(Context context)
        {
            var view = new SpotView();
            Rewind.spots.add(view);
            return view;
        }

        public void updateNSView(SpotView view, Context context)
        {
            view.tab = tab;
            view.back = back;
        }
    }

    public sealed class SpotView : NSView
    {
        public bool back = true;
    }

    private sealed class Pick : NSMenuItem
    {
        private readonly Action run;

        private void fire()
        {
            run();
        }
    }
}

private record struct TabPill : View
{
    public readonly Browser browser;

    public Preferences prefs;

    public Tab tab;

    public Navigation nav;

    public readonly bool live;

    public readonly double width;

    public readonly double room;

    public readonly Namespace.ID pill;

    public readonly Action close;

    private readonly bool editing;

    private readonly bool lettering;

    private readonly bool selected;

    private readonly long refusals;

    public TabPill(Browser browser, Preferences prefs, Tab tab, bool live, double width, double room, Namespace.ID pill, Action close)
    {
        this.browser = browser;
        this.prefs = prefs;
        this.tab = tab;
        nav = tab.nav;
        this.live = live;
        this.width = width;
        this.room = room;
        this.pill = pill;
        this.close = close;
        editing = (browser.editingTab == tab.id);
        lettering = (browser.editingPin == tab.id);
        selected = browser.selectedTabIDs.contains(tab.id);
        refusals = browser.refusals;
    }

    private bool hovering = false;

    private bool dwelled = false;

    private double shake = 0;

    private bool pressed = false;

    private bool selectedOnPress = false;

    private string? memory;

    private bool pinned
    {
        get
        {
            return ((tab.pin != null) && (!editing));
        }
    }

    private bool compact
    {
        get
        {
            return (((!editing) && (!pinned)) && (titleRoom < Metrics.tabTitleRoom));
        }
    }

    private bool compactCross
    {
        get
        {
            return ((live && hovering) && dwelled);
        }
    }

    private bool crossBeside
    {
        get
        {
            return Metrics.tabCrossBeside(span: span);
        }
    }

    private double titleRoom
    {
        get
        {
            var room = (width - Metrics.tabFixed);
            if (tab.isBlank)
            {
                room += (Metrics.tabMark + Metrics.tabSpacing);
            }
            if ((tab.bench && (!tab.agent)))
            {
                room -= (Metrics.tabGlyph + Metrics.tabSpacing);
            }
            if (tab.shy)
            {
                room -= (Metrics.tabGlyph + Metrics.tabSpacing);
            }
            if (tab.recording)
            {
                room -= (Metrics.tabGlyph + Metrics.tabSpacing);
            }
            room -= (checked((double)(CaptureSign.count(tab))) * ((Metrics.tabGlyph + Metrics.tabSpacing)));
            if ((!tab.blockedPopups.isEmpty))
            {
                room -= (Metrics.tabSign + Metrics.tabSpacing);
            }
            if ((tab.translation != null))
            {
                room -= (Metrics.tabSign + Metrics.tabSpacing);
            }
            return room;
        }
    }

    private bool atRest
    {
        get
        {
            return (rest != null);
        }
    }

    private bool dim
    {
        get
        {
            return (((((prefs.dimsSleepingTabs || (browser.group(of: tab) != null))) && tab.looksAsleep) && (!live)) && (!hovering));
        }
    }

    private string crossSymbol
    {
        get
        {
            return "xmark";
        }
    }

    private string crossHelp
    {
        get
        {
            return "Close Tab";
        }
    }

    private double span
    {
        get
        {
            if (editing)
            {
                return Math.Min(340, room);
            }
            return (pinned ? Metrics.pinWidth : width);
        }
    }

    private Color colour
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
}

internal record struct Carried(long index, List<double> steps, bool vertical, string space, Action<CGPoint>? onDrop, Action<Tab, CGPoint>? onDropTab, Func<Tab, CGPoint, GroupDropTarget?>? groupDestination, LooseFrames? loose, Func<bool, bool>? outside, Browser? browser, Tab? tab, Func<CGPoint, bool>? cross, Func<CGPoint?, bool>? land, bool faded, Action<long>? showPlace, Action<bool>? holding, double? place, bool reportsGroup, RowPlacementGesture? placement, bool cancelsOnEscape, string? heading, bool editingHeading, Action<long> move) : ViewModifier
{
    public long index { get; init; } = index;
    public List<double> steps { get; init; } = steps;
    public bool vertical { get; init; } = vertical;
    public string space { get; init; } = space;
    public Action<long> move { get; init; } = move;
    private bool held = false;

    private long from = 0;

    private double start = 0;

    private double travel = 0;

    private bool reordered = false;

    private bool lifted = false;

    private double? origin;

    private bool carrying = false;

    private bool escaped = false;

    private bool overPage = false;

    private bool merging = false;

    private bool guided
    {
        get
        {
            return (placement != null);
        }
    }

    private bool drawsPreview
    {
        get
        {
            return (guided || (heading != null));
        }
    }

    public static long slot(double at, long carrying, List<double> @in)
    {
        if (!(@in.indices.contains(carrying)))
        {
            return carrying;
        }
        var others = @in;
        others.remove(at: carrying);
        var slot = carrying;
        var before = leading(of: slot, @in: others);
        while ((slot < others.count) && (at > ((before + others)[slot] / 2)))
        {
            before += others[slot];
            slot += 1;
        }
        while ((slot > 0) && (at < ((before - others)[(slot - 1)] / 2)))
        {
            slot -= 1;
            before -= others[slot];
        }
        return slot;
    }

    private void catchUp(Browser browser, CGPoint at)
    {
        if (!(vertical && held && (!lifted) && browser.prefs.dropsOntoTabs && (tab is { } __swiftOptional27) && (__swiftOptional27.pin == null)))
        {
            return;
        }
        if (browser.prefs.usesTabGroups && ((browser.group(of: __swiftOptional27) != null) || (groupDestination(__swiftOptional27, at) != null)))
        {
            return;
        }
        var target = Carried.slot(at: (start + travel), carrying: index, @in: steps);
        if ((target != index))
        {
            move(target);
        }
    }

    public static long slot(double pointer, long carrying, List<double> @in)
    {
        if (!(@in.indices.contains(carrying)))
        {
            return carrying;
        }
        var others = @in;
        var own = others.remove(at: carrying);
        var through = (0.5 + TabDrag.ontoShare);
        var slot = carrying;
        var before = leading(of: slot, @in: others);
        while ((slot < others.count) && (pointer > (((before + own) + others)[slot] * through)))
        {
            before += others[slot];
            slot += 1;
        }
        while ((slot > 0) && (pointer < ((before - others)[(slot - 1)] * through)))
        {
            slot -= 1;
            before -= others[slot];
        }
        return slot;
    }
}

private struct RowCarryingKey : EnvironmentKey
{
    public static readonly bool defaultValue = false;
}

internal static class CarryGuard
{
    private static Dictionary<Guid, Action> carries = new Dictionary<Guid, Action> {  };

    private static Dictionary<Guid, Action> escapes = new Dictionary<Guid, Action> {  };

    private static Any? monitor;

    public static long count
    {
        get
        {
            return carries.count;
        }
    }

    public static bool close(Guid id)
    {
        if (!((carries.removeValue(forKey: id) != null)))
        {
            return false;
        }
        escapes[id] = null;
        if (carries.isEmpty)
        {
            stop();
        }
        return true;
    }

    private static void stop()
    {
        if ((monitor is { } __swiftOptional28))
        {
            NSEvent.removeMonitor(__swiftOptional28);
        }
        monitor = null;
    }
}

internal struct TabAddressField : NSViewRepresentable
{
    public Browser browser;

    public Coordinator makeCoordinator()
    {
        return new Coordinator(browser: browser);
    }

    public static void dismantleNSView(NSTextField field, Coordinator coordinator)
    {
        coordinator.unwatch();
    }

    public sealed class Coordinator : NSObject, NSTextFieldDelegate
    {
        public Browser browser;

        public Tab.ID? tab;

        public bool claimed = false;

        public bool typing = false;

        private bool deleting = false;

        public Coordinator(Browser browser)
        {
            this.browser = browser;
        }

        private Any? watcher;

        public void unwatch()
        {
            if ((watcher is { } __swiftOptional34))
            {
                NSEvent.removeMonitor(__swiftOptional34);
            }
            watcher = null;
        }
    }
}

internal record struct TabMenu(Action close) : View
{
    public Action close { get; init; } = close;
    public Browser browser;

    public Tab tab;

    public View body
    {
        get
        {
            if (browser.isPickedAmongOthers(tab))
            {
                manyMenu;
            }
            else
            {
                singleMenu;
            }
        }
    }
}

internal record struct TabPress(bool enabled, bool active, Binding<bool>? pressing, Action<bool>? again, Func<bool> standsAside, Action act) : ViewModifier
{
    public bool enabled { get; init; } = enabled;
    public bool active { get; init; } = active;
    public Action act { get; init; } = act;
    public bool selected;

    public static readonly double travel = 4;

    public static TimeInterval? openedAt;
}

internal record struct Give(bool pressed) : ViewModifier
{
    public bool pressed { get; init; } = pressed;
    public View body(Content content)
    {
        return content.animation((pressed ? Motion.quick : Motion.settle), (__swiftArg52_0) => __swiftArg52_0.scaleEffect(((pressed && (!Motion.reduced)) ? Motion.give : 1)));
    }
}

internal record struct ModifiedTabClick(Browser browser, Tab tab, bool enabled = true, bool allowsOptionActions = true) : ViewModifier
{
    public Browser browser { get; init; } = browser;
    public Tab tab { get; init; } = tab;
}

internal static class TabClick
{
    private static (NSEvent.ModifierFlags flags, TimeInterval at)? last;

    private static (long count, TimeInterval at)? down;

    public static readonly TimeInterval fresh = 0.5;

    public static NSEvent.ModifierFlags flags
    {
        get
        {
            if ((last is { } __swiftOptional53) && ((ProcessInfo.processInfo.systemUptime - __swiftOptional53.at) < fresh))
            {
                return __swiftOptional53.flags;
            }
            return NSEvent.modifierFlags;
        }
    }

    public static long clicks
    {
        get
        {
            if ((down is { } __swiftOptional54) && ((ProcessInfo.processInfo.systemUptime - __swiftOptional54.at) < fresh))
            {
                return __swiftOptional54.count;
            }
            return 1;
        }
    }

    public static void forget()
    {
        last = null;
        down = null;
    }
}

internal record struct OneClick(bool @double, Func<bool> standsAside, Action act) : ViewModifier
{
    public bool @double { get; init; } = @double;
    public Action act { get; init; } = act;
    public View body(Content content)
    {
        return content.onTapGesture(count: (@double ? 2 : 1), () => { if ((!CloseClick.holds) && (!standsAside)()) {     act(); } });
    }
}

internal record struct CloseClick(bool armed, Guid? tab, Action act) : NSViewRepresentable
{
    public bool armed { get; init; } = armed;
    public Action act { get; init; } = act;
    private static TimeInterval? claimed;

    private static TimeInterval? released;

    public static bool holds
    {
        get
        {
            return holds(NSApp.currentEvent);
        }
    }

    public static void pressed()
    {
        claimed = null;
        released = null;
    }

    public NSView makeNSView(Context context)
    {
        return new Cross();
    }

    public sealed class Cross : NSView
    {
        public bool armed = false;

        public Guid? tab;

        private bool pressed = false;
    }
}

internal record struct MiddleClick(bool command, Action act) : NSViewRepresentable
{
    public Action act { get; init; } = act;
    public NSView makeNSView(Context context)
    {
        return new Catch();
    }

    public class Catch : NSView
    {
        public bool command = false;

        private bool pressed = false;
    }
}

internal record struct Ring(double size = 10) : NSViewRepresentable
{
    public RingView makeNSView(Context context)
    {
        return new RingView();
    }

    public void updateNSView(RingView view, Context context)
    {
    }

    public CGSize? sizeThatFits(ProposedViewSize proposal, RingView nsView, Context context)
    {
        return new CGSize(width: size, height: size);
    }
}

internal struct PinField : NSViewRepresentable
{
    public Browser browser;

    public Tab tab;

    public Coordinator makeCoordinator()
    {
        return new Coordinator(browser: browser, tab: tab);
    }

    public sealed class Coordinator : NSObject, NSTextFieldDelegate
    {
        public Browser browser;

        public Tab tab;

        public bool claimed = false;

        public bool typing = false;

        public Coordinator(Browser browser, Tab tab)
        {
            this.browser = browser;
            this.tab = tab;
        }

        public void controlTextDidEndEditing(Notification note)
        {
            var browser = browser;
            DispatchQueue.main.async(() => browser.endPinEdit());
        }
    }
}
