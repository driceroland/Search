// Generated from Sources/Search/TabSwitcher.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class TabSwitcher : ObservableObject
{
    public enum Direction
    {
        left,
        right,
        up,
        down,
    }

    public enum Action
    {
        close,
        reload,
        mute,
        keep,
    }

    private List<Tab.ID> recentIDs = new List<Tab.ID> {  };

    private List<Tab.ID> usedIDs = new List<Tab.ID> {  };

    public List<Tab.ID> candidates = new List<Tab.ID> {  };

    public List<Tab.ID> moons = new List<Tab.ID> {  };

    public static readonly long maxMoons = 9;

    private static readonly long maxCards = 10;

    public long moonColumns
    {
        get
        {
            return (((moons.count + 2)) / 3);
        }
    }

    public long moonsPerColumn
    {
        get
        {
            return ((moonColumns == 0) ? 0 : ((((moons.count + moonColumns) - 1)) / moonColumns));
        }
    }

    public Tab.ID? selectedID;

    public bool visible = false;

    private Dictionary<Tab.ID, (Uri address, NSImage image)> previews = new Dictionary<Tab.ID, (Uri address, NSImage image)> {  };

    public Dictionary<Tab.ID, Tab.ID> partners = new Dictionary<Tab.ID, Tab.ID> {  };

    public CGRect panelFrame = CGRect.zero;

    public CGRect moonsFrame = CGRect.zero;

    public Dictionary<Tab.ID, CGRect> cardFrames = new Dictionary<Tab.ID, CGRect> {  };

    public Dictionary<Tab.ID, CGRect> closeFrames = new Dictionary<Tab.ID, CGRect> {  };

    private CGPoint? rest;

    private bool moved = false;

    public Tab.ID? card(CGPoint at)
    {
        return cardFrames.first((__swiftArg2_0) => (__swiftArg2_0.value.contains(at) && ring.contains(__swiftArg2_0.key)))?.key;
    }

    public Tab.ID? home;

    private bool moonsLead = false;

    private List<Tab.ID> ring
    {
        get
        {
            return (moonsLead ? (moons + candidates) : (candidates + moons));
        }
    }

    private readonly Action<Tab, Action<NSImage?>> picture;

    public TabSwitcher(Action<Tab, Action<NSImage?>> picture = (__swiftArg3_0, __swiftArg3_1) => __swiftArg3_0.preview(width: 180, __swiftArg3_1))
    {
        this.picture = picture;
    }

    private Dictionary<Tab.ID, Guid> previewRequests = new Dictionary<Tab.ID, Guid> {  };

    private Dictionary<Tab.ID, Waiting> leftBehind = new Dictionary<Tab.ID, Waiting> {  };

    private Guid? capturing;

    private DispatchWorkItem? picturing;

    private DispatchWorkItem? reveal;

    private bool previewRequested = false;

    public bool active
    {
        get
        {
            return (home != null);
        }
    }

    public Tab.ID? lastLeft(HashSet<Tab.ID> among, Tab.ID other)
    {
        return recentIDs.first((__swiftArg4_0) => ((__swiftArg4_0 != other) && among.contains(__swiftArg4_0)));
    }

    public void step(List<Tab.ID> row, Tab.ID current, bool backwards, List<Tab.ID> moons = new List<Tab.ID> {  }, bool behindFirst = false)
    {
        if (!(active))
        {
            if (!(row.contains(current)))
            {
                return;
            }
            var planet = ordered(row: row, current: current, behindFirst: behindFirst);
            begin(home: current, planet: planet, moons: moons.filter((__swiftArg10_0) => (!planet.contains)(__swiftArg10_0)), moonsLead: false, backwards: backwards);
            return;
        }
        walk(backwards: backwards);
    }

    public void openedBehind(Tab.ID id)
    {
        usedIDs = (new[] { id } + usedIDs.filter)((__swiftArg11_0) => (__swiftArg11_0 != id));
    }

    public void redraw()
    {
        objectWillChange.send();
    }

    public Tab.ID? finish(Tab.ID? picking = null)
    {
        var target = (picking ?? selectedID);
        var valid = target.flatMap((__swiftArg14_0) => (ring.contains(__swiftArg14_0) ? __swiftArg14_0 : null));
        cancel();
        return valid;
    }

    private bool kept(Tab.ID id)
    {
        return recentIDs.prefix(Self.maxCards).contains(id);
    }

    public void forget(Tab.ID id)
    {
        leftBehind[id] = null;
        previewRequests[id] = null;
        if ((previews[id] != null))
        {
            previews[id] = null;
        }
    }

    private void prune(Func<Tab.ID, bool> to)
    {
        previewRequests = previewRequests.filter((__swiftArg15_0) => to(__swiftArg15_0.key));
        if (previews.keys.contains(where: (__swiftArg16_0) => (!to)(__swiftArg16_0)))
        {
            previews = previews.filter((__swiftArg17_0) => to(__swiftArg17_0.key));
        }
    }

    public NSImage? preview(Tab @for)
    {
        if (!(((!@for.asleep) || @for.hasKeptPicture)))
        {
            return null;
        }
        return preview(@for: @for.id, address: @for.address);
    }

    public void cachePreview(NSImage image, Tab.ID @for, Uri address)
    {
        var shown = (ring.contains(@for) || candidates.contains)((__swiftArg19_0) => (partners[__swiftArg19_0] == @for));
        if (!((kept(@for) || ((visible && shown)))))
        {
            return;
        }
        previews[@for] = (address, image);
    }
}

internal record struct TabSwitcherOverlay(Func<Tab.ID, Tab?> tab, Tab.ID? current, Tab.ID? host, bool glassy, Action<Tab.ID> pick) : View
{
    public Func<Tab.ID, Tab?> tab { get; init; } = tab;
    public Tab.ID? current { get; init; } = current;
    public Action<Tab.ID> pick { get; init; } = pick;
    public TabSwitcher switcher;

    private static readonly double moonScale = 0.62;

    public static double moonSize(double? screens)
    {
        if (!((screens is { } __swiftOptional21)))
        {
            return 0.8;
        }
        return (0.6 + (0.4 * CGFloat))(Math.Min(1, Math.Max(0, (log2(__swiftOptional21) / 4))));
    }

    private struct PanelFrame : PreferenceKey
    {
        public static readonly CGRect defaultValue = CGRect.zero;
    }

    private struct MoonsFrame : PreferenceKey
    {
        public static readonly CGRect defaultValue = CGRect.zero;
    }

    private struct CardFrames : PreferenceKey
    {
        public static readonly Dictionary<Tab.ID, CGRect> defaultValue = new Dictionary<Tab.ID, CGRect> {  };

        public static void reduce(Dictionary<Tab.ID, CGRect> value, Func<Dictionary<Tab.ID, CGRect>> nextValue)
        {
            value.merge(nextValue(), (__swiftArg22_0, __swiftArg22_1) => __swiftArg22_1);
        }
    }

    private struct CloseFrames : PreferenceKey
    {
        public static readonly Dictionary<Tab.ID, CGRect> defaultValue = new Dictionary<Tab.ID, CGRect> {  };

        public static void reduce(Dictionary<Tab.ID, CGRect> value, Func<Dictionary<Tab.ID, CGRect>> nextValue)
        {
            value.merge(nextValue(), (__swiftArg23_0, __swiftArg23_1) => __swiftArg23_1);
        }
    }
}
