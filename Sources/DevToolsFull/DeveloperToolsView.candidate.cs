// Generated from Sources/DevToolsFull/DeveloperToolsView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperToolsStyle
{
    public static readonly double gutter = 8;

    public static readonly double controlHeight = 22;

    public static readonly double controlSpacing = 4;

    public static readonly double controlRadius = 5;

    public static readonly double rowHeight = 22;

    public static readonly double toolbarHeight = 28;

    public static readonly double paneInset = (gutter + 14);

    public static readonly double stackSpacing = 5;
}

internal record struct DeveloperToolsView(Action retry) : View
{
    public Action retry { get; init; } = retry;
    public DeveloperToolsSession session;

    public DeveloperTools tools;

    public DeveloperExtensionPanelState extensionPanels;

    private string filter = "";

    private Dictionary<DeveloperToolsTab, double> tabWidths = new Dictionary<DeveloperToolsTab, double> {  };

    private double stripWidth = 10_000;

    private DeveloperPanel? dragging;

    private double? drawerDragStart;

    private DeveloperToolsContext context
    {
        get
        {
            return new DeveloperToolsContext(session: session, tools: tools, shell: shell);
        }
    }

    private bool viewportEnabled
    {
        get
        {
            return context.viewportEnabled;
        }
    }

    private void toggleViewport()
    {
        context.toggleViewport();
    }

    private struct Panels : View
    {
        public readonly DeveloperToolsView owner;

        private DeveloperToolsSession session;

        private DeveloperTools tools;

        public Panels(DeveloperToolsView owner)
        {
            this.owner = owner;
            session = owner.session;
            tools = owner.tools;
        }

        public View body
        {
            get
            {
                return owner.panels;
            }
        }
    }

    private View sourceList
    {
        get
        {
            return new DeveloperSourcesNavigator(session: session, filter: filter);
        }
    }

    private View sourceEditor
    {
        get
        {
            return new DeveloperSourceEditor(session: session, (__swiftArg15_0) => empty(__swiftArg15_0));
        }
    }

    private View debuggerSidebar
    {
        get
        {
            return new DeveloperDebuggerSidebar(session: session);
        }
    }

    private bool matches(string @string)
    {
        return (filter.isEmpty || @string.localizedCaseInsensitiveContains(filter));
    }

    private View icon(string image, string label, bool active = false, Action action)
    {
        return new DeveloperPanelIcon(symbol: image, title: label, active: active, action: action);
    }
}

private struct DeveloperTabWidths : PreferenceKey
{
    public static readonly Dictionary<DeveloperToolsTab, double> defaultValue = new Dictionary<DeveloperToolsTab, double> {  };

    public static void reduce(Dictionary<DeveloperToolsTab, double> value, Func<Dictionary<DeveloperToolsTab, double>> nextValue)
    {
        value.merge(nextValue(), (__swiftArg16_0, __swiftArg16_1) => __swiftArg16_1);
    }
}

private record struct DeveloperExtensionPanelView(NSView panel) : NSViewRepresentable
{
    public NSView panel { get; init; } = panel;
    public NSView makeNSView(Context context)
    {
        var container = new NSView();
        updateNSView(container, context: context);
        return container;
    }

    public static void dismantleNSView(NSView container, void coordinator)
    {
        foreach (var panel in container.subviews)
        {
            panel.removeFromSuperview();
        }
    }
}

private record struct DeveloperTabDrop(DeveloperPanel target, DeveloperToolsShell shell) : DropDelegate
{
    public DeveloperPanel target { get; init; } = target;
    public DeveloperToolsShell shell { get; init; } = shell;
    public DeveloperPanel? dragging;

    public bool performDrop(DropInfo info)
    {
        dragging = null;
        return true;
    }
}
