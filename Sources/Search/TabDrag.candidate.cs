// Generated from Sources/Search/TabDrag.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SplitDropZone(Browser browser, Tab? tab, Kind kind) : NSViewRepresentable
{
    public Browser browser { get; init; } = browser;
    public Tab? tab { get; init; } = tab;
    public Kind kind { get; init; } = kind;
    public enum Kind
    {
        stage,
        strip,
    }

    public Marker makeNSView(Context context)
    {
        var view = new Marker();
        view.browser = browser;
        view.tab = tab;
        view.kind = kind;
        TabDrag.shared.register(view);
        return view;
    }

    public void updateNSView(Marker view, Context context)
    {
        view.browser = browser;
        view.tab = tab;
        view.kind = kind;
    }

    public CGSize? sizeThatFits(ProposedViewSize proposal, Marker nsView, Context context)
    {
        return proposal.replacingUnspecifiedDimensions();
    }

    public static void dismantleNSView(Marker view, void coordinator)
    {
        TabDrag.shared.unregister(view);
    }

    public sealed class Marker : NSView, TabDropTarget
    {
        public Kind kind = Kind.strip;
    }
}

internal sealed class PairSeparation : ObservableObject
{
    public Tab.ID? leaving;

    private PairSeparation()
    {
    }
}

internal sealed class TabMerge : ObservableObject
{
    public record struct Shown(ObjectIdentifier browserID, Tab.ID targetID, Tab.ID sourceID, bool onLeft)
    {
        public ObjectIdentifier browserID { get; init; } = browserID;
        public Tab.ID targetID { get; init; } = targetID;
        public Tab.ID sourceID { get; init; } = sourceID;
        public bool onLeft { get; init; } = onLeft;
    }

    public Shown? shown;

    private TabMerge()
    {
    }
}

internal sealed class TabDrag : ObservableObject
{
    public record struct Preview(ObjectIdentifier browserID, Tab.ID targetID, Side side, Tab.ID? sourceID = null)
    {
        public ObjectIdentifier browserID { get; init; } = browserID;
        public Tab.ID targetID { get; init; } = targetID;
        public Side side { get; init; } = side;
    }

    public Preview? preview;

    public Tab.ID? cancelledID;

    public Over? over;

    public record struct Over(ObjectIdentifier browserID, Tab.ID targetID, HashSet<Side>? whole = null)
    {
        public ObjectIdentifier browserID { get; init; } = browserID;
        public Tab.ID targetID { get; init; } = targetID;
    }

    private sealed class WeakMarker
    {
        public WeakMarker(TabDropTarget view)
        {
            this.view = view;
        }
    }

    private Dictionary<ObjectIdentifier, WeakMarker> markers = new Dictionary<ObjectIdentifier, WeakMarker> {  };

    private Drop target = Drop.outside;

    private (Tab.ID leaving, Tab.ID? before)? separation;

    private Tab.ID? putAway;

    private Any? escapeMonitor;

    private bool inColumn = false;

    public static readonly double settle = 6;

    public static readonly TimeInterval parting = 0.3;

    public static readonly TimeInterval pressed = 10;

    public static readonly double ontoShare = 0.25;

    private List<(NSPoint point, TimeInterval at)> trail = new List<(NSPoint point, TimeInterval at)> {  };

    private DispatchWorkItem? recheck;

    private TabDrag()
    {
    }

    public void register(TabDropTarget view)
    {
        markers[new ObjectIdentifier(view)] = new WeakMarker(view);
    }

    public void unregister(TabDropTarget view)
    {
        markers[new ObjectIdentifier(view)] = null;
    }

    private void showSeparation((Tab.ID leaving, Tab.ID? before)? shown)
    {
        separation = shown;
        if ((PairSeparation.shared.leaving != shown?.leaving))
        {
            PairSeparation.shared.leaving = shown?.leaving;
        }
    }

    public static NSPoint? testPointer;

    private void removeMonitor()
    {
        if ((escapeMonitor is { } __swiftOptional9))
        {
            NSEvent.removeMonitor(__swiftOptional9);
        }
        escapeMonitor = null;
    }

    private List<Tab.ID> pair(Tab.ID of, Browser browser)
    {
        return (browser.tabs.first((__swiftArg15_0) => (__swiftArg15_0.id == of)).flatMap((__swiftArg16_0) => browser.split(@for: __swiftArg16_0)?.tabs) ?? new[] { of });
    }
}
