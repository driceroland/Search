// Generated from Sources/DevToolsFull/DeveloperElementsView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperElementsView : View
{
    public DeveloperElementsView() { }

    public DeveloperToolsSession session;

    private DeveloperDOMTreeModel.AdoptedSheet? adoptedSelection;

    public enum Sidebar
    {
        styles,
        computed,
        layout,
        listeners,
        breakpoints,
        properties,
        accessibility,
    }

    public static class SidebarRawValues
    {
        public static string RawValue(Sidebar value) => value switch
        {
            Sidebar.styles => "Styles",
            Sidebar.computed => "Computed",
            Sidebar.layout => "Layout",
            Sidebar.listeners => "Event Listeners",
            Sidebar.breakpoints => "DOM Breakpoints",
            Sidebar.properties => "Properties",
            Sidebar.accessibility => "Accessibility",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }
}

internal struct DeveloperDOMTreeView : View
{
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;

    private DeveloperIssuesModel issues;

    private Edit? editing;

    private string draft = "";

    private bool switching = false;

    private bool searching = false;

    private string query = "";

    private List<long> matches = new List<long> {  };

    private long match = 0;

    private string searchedFor = "";

    private Task<void, Never>? searchTask;

    private long? dropTarget;

    private double viewport = 0;

    private double viewportWidth = 0;

    private bool badgeSettings = false;

    private bool accessibilityTree = false;

    private bool wrapLines = false;

    private bool gridBadges = true;

    private bool flexBadges = true;

    private bool scrollBadges = true;

    private bool eventBadges = true;

    private bool subgridBadges = true;

    private bool containerBadges = true;

    private bool scrollSnapBadges = true;

    private bool topLayerBadges = true;

    private bool slotBadges = true;

    private bool anchorBadges = true;

    private Focus? focus;

    private DeveloperDOMTreeModel tree;

    private long? pendingScroll;

    private long? clicked;

    public DeveloperDOMTreeView(DeveloperToolsSession session, DeveloperElementsState elements)
    {
        _session = new ObservedObject(wrappedValue: session);
        _elements = new ObservedObject(wrappedValue: elements);
        _issues = new ObservedObject(wrappedValue: DeveloperIssuesModel.model(@for: session));
        _tree = new StateObject(wrappedValue: new DeveloperDOMTreeModel(session: session));
    }

    public static readonly double rowHeight = 16;

    public static readonly double indent = 12;

    public static readonly double wrapMinimum = 220;

    public static double leading(long depth)
    {
        return ((checked((double)(Math.Min(60, depth))) * indent) + DeveloperToolsStyle.gutter);
    }

    private double contentWidth
    {
        get
        {
            if (wrapLines)
            {
                return Self.wrappedWidth(depth: tree.deepest, visible: viewportWidth);
            }
            var widest = tree.widest;
            var line = ((((Self.leading(widest.depth) + Self.rowHeight) + CGFloat)(widest.columns) * Self.characterWidth) + 90);
            return Math.Max(viewportWidth, line);
        }
    }

    public static double wrappedWidth(long depth, double visible)
    {
        return Math.Max(visible, (((leading(depth) + rowHeight) + wrapMinimum) + DeveloperToolsStyle.gutter));
    }

    private void step(long direction)
    {
        if ((query != searchedFor))
        {
            searchTask?.cancel();
            var typed = query;
            searchTask = new Task(() => await search(typed));
            return;
        }
        if (!((!matches.isEmpty)))
        {
            return;
        }
        match = ((((match + direction) + matches.count)) % matches.count);
        session.selectNode(matches[match]);
    }

    private long? selectedInTree
    {
        get
        {
            return (session.selectedNode.flatMap((__swiftArg12_0) => session.nodes[__swiftArg12_0]?.id) ?? elements.adoptedSelection?.id);
        }
    }

    private View interactiveRow(Row row)
    {
        DeveloperDOMRowCounter.rendered += 1;
        return nodeRow(row);
    }

    private void setDropTarget(long id, bool inside)
    {
        if (inside)
        {
            dropTarget = id;
        }
        else
        {
            if ((dropTarget == id))
            {
                dropTarget = null;
            }
        }
    }

    public static readonly string anchoredPrefix = "anchored:";

    private View badge(string kind, long @for)
    {
        var on = (elements.containers.first((__swiftArg17_0) => (__swiftArg17_0.id == @for))?.showing == true);
        return new DeveloperDOMOverlayBadge(name: kind, on: on, () => session.setOverlay(@for, on: (!on)));
    }

    private View linkItems(Uri link)
    {
        string address = link.absoluteString;
        new Button("Open in new tab", () => DevHost.open(link));
        new Button("Copy link address", () => DeveloperToolsSession.copyToPasteboard(address));
        if (session.resources.contains(where: (__swiftArg28_0) => (__swiftArg28_0.url == address)))
        {
            new Button("Reveal in Sources panel", () => session.revealSource(url: address, line: 1));
        }
        if (session.requests.contains(where: (__swiftArg30_0) => (__swiftArg30_0.url == address)))
        {
            new Button("Reveal in Network panel", () => DeveloperApplicationMore.revealInNetwork(address, @in: session));
        }
        new Divider();
    }
}

internal record struct DeveloperPanelIcon(string symbol, string title, bool active, Action action) : View
{
    public string symbol { get; init; } = symbol;
    public string title { get; init; } = title;
    public Action action { get; init; } = action;
    private bool hovering = false;
}

internal static class DeveloperElementsKeys
{
    public enum Clipboard
    {
        copy,
        cut,
        paste,
    }

    public record struct Actions(Action find, Func<bool, bool> findNext, Action undo, Action redo, Func<Clipboard, bool> clipboard);

    public static Actions? actions;

    public static bool treeFocused = false;

    private static bool clickedInside = false;
}

internal struct DeveloperElementsKeyRegion : NSViewRepresentable
{
    public RegionView makeNSView(Context context)
    {
        return new RegionView();
    }

    public void updateNSView(RegionView view, Context context)
    {
    }
}
