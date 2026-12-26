// Generated from Sources/DevToolsFull/DeveloperDebuggerSidebar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperDebuggerSidebar : View
{
    public DeveloperToolsSession session;

    public DeveloperDebugger debugger;

    private bool addingWatch = false;

    private string newWatch = "";

    private DeveloperDebugger.Watch.ID? editingWatch;

    private string editedWatch = "";

    private bool addingURL = false;

    private string newURL = "";

    private DeveloperDebugger.Breakpoint.ID? editingBreakpoint;

    private string? editingValue;

    private string editedValue = "";

    private string eventFilter = "";

    public DeveloperDebuggerSidebar(DeveloperToolsSession session)
    {
        this.session = session;
        debugger = session.debugger;
    }

    public enum Pane
    {
        watch,
        breakpoints,
        scope,
        threads,
        callStack,
        xhr,
        dom,
        events,
        globals,
        csp,
    }

    public static class PaneRawValues
    {
        public static string RawValue(Pane value) => value switch
        {
            Pane.watch => "Watch",
            Pane.breakpoints => "Breakpoints",
            Pane.scope => "Scope",
            Pane.threads => "Threads",
            Pane.callStack => "Call Stack",
            Pane.xhr => "XHR/fetch breakpoints",
            Pane.dom => "DOM breakpoints",
            Pane.events => "Event listener breakpoints",
            Pane.globals => "Global Listeners",
            Pane.csp => "CSP violation breakpoints",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private struct PaneView : View
    {
        public readonly DeveloperDebuggerSidebar sidebar;

        public readonly Pane pane;

        private DeveloperToolsSession session;

        private DeveloperDebugger debugger;

        public PaneView(DeveloperDebuggerSidebar sidebar, Pane pane)
        {
            this.sidebar = sidebar;
            this.pane = pane;
            session = sidebar.session;
            debugger = sidebar.debugger;
        }
    }

    private View watchActions
    {
        get
        {
            new DeveloperPanelIcon(symbol: "plus", title: "Add watch expression", size: 18, () => { addingWatch = true; newWatch = ""; });
            new DeveloperPanelIcon(symbol: "arrow.clockwise", title: "Refresh watch expressions", size: 18, () => debugger.refreshWatches());
        }
    }

    private View breakpointsMenu
    {
        get
        {
            new Button("Remove all breakpoints", () => debugger.removeBreakpoints());
            new Button("Disable all breakpoints", () => debugger.setBreakpointsEnabled(false));
            new Button("Enable all breakpoints", () => debugger.setBreakpointsEnabled(true));
        }
    }

    private record struct ThreadRow(string id, string title, string url)
    {
        public string id { get; init; } = id;
        public string title { get; init; } = title;
        public string url { get; init; } = url;
    }

    private List<DeveloperDebugger.CallFrame> visibleFrames(List<DeveloperDebugger.CallFrame> frames)
    {
        return frames.filter((__swiftArg9_0) => (debugger.showIgnoreListed || (!debugger.isIgnored)(__swiftArg9_0)));
    }

    private View xhrActions
    {
        get
        {
            return new DeveloperPanelIcon(symbol: "plus", title: "Add XHR/fetch breakpoint", size: 18, () => { addingURL = true; newURL = ""; });
        }
    }
}

internal record struct DeveloperObjectRowView(DeveloperDebugger.ObjectRow row) : View
{
    public DeveloperDebugger.ObjectRow row { get; init; } = row;
    public DeveloperDebugger debugger;
}

internal record struct DeveloperObjectMenu(DeveloperDebugger debugger, DeveloperDebugger.ObjectRow row) : View
{
    public DeveloperDebugger debugger { get; init; } = debugger;
    public DeveloperDebugger.ObjectRow row { get; init; } = row;
}

internal record struct DeveloperHoverValueView(string expression, DeveloperDebugger.RemoteValue value, string path) : View
{
    public string expression { get; init; } = expression;
    public DeveloperDebugger.RemoteValue value { get; init; } = value;
    public string path { get; init; } = path;
    public DeveloperDebugger debugger;
}

internal record struct DeveloperBreakpointMarker(DeveloperDebugger.Breakpoint.Kind kind, bool enabled = true) : View
{
    public DeveloperDebugger.Breakpoint.Kind kind { get; init; } = kind;
}

internal struct DeveloperBreakpointEditor : View
{
    public DeveloperDebugger debugger;

    public readonly string url;

    public readonly long line;

    public readonly long? column;

    public DeveloperDebugger.Breakpoint.Kind kind;

    public string expression;

    public string? snippet;

    public readonly Action done;

    public DeveloperBreakpointEditor(DeveloperDebugger debugger, string url, long line, long? column = null, DeveloperDebugger.Breakpoint.Kind kind, string expression = "", string? snippet = null, Action done)
    {
        this.debugger = debugger;
        this.url = url;
        this.line = line;
        this.column = column;
        _kind = new State(initialValue: kind);
        _expression = new State(initialValue: expression);
        this.snippet = snippet;
        this.done = done;
    }

    private void save()
    {
        debugger.setBreakpoint(url: url, line: line, column: column, kind: kind, expression: expression, snippet: snippet);
        done();
    }
}

internal struct DeveloperDeactivateBreakpointsButton : View
{
    public DeveloperDebugger debugger;

    public View body
    {
        get
        {
            var active = debugger.breakpointsActive;
            new DeveloperPanelIcon(symbol: (active ? "arrowshape.right" : "arrowshape.right.fill"), title: (active ? "Deactivate breakpoints (⌘F8)" : "Activate breakpoints (⌘F8)"), active: (!active), () => debugger.setBreakpointsActive((!active)));
        }
    }
}

private struct DeveloperDebuggerShortcuts : View
{
    public DeveloperToolsSession session;

    public DeveloperDebugger debugger;

    private static KeyEquivalent function(long key)
    {
        return new KeyEquivalent(new Character((new UnicodeScalar(checked((ushort)(key))) ?? " ")));
    }
}

private record struct DeveloperHoverButton(string symbol, string title, Action action) : View
{
    public string symbol { get; init; } = symbol;
    public string title { get; init; } = title;
    public Action action { get; init; } = action;
    private bool hovering = false;
}

private record struct DeveloperFocusedField(string placeholder, Action commit, Action cancel) : View
{
    public string placeholder { get; init; } = placeholder;
    public Action commit { get; init; } = commit;
    public Action cancel { get; init; } = cancel;
    public string text;

    private bool focused;
}

private record struct DeveloperMixedCheckbox(string title, State state, bool enabled, Action action) : NSViewRepresentable
{
    public string title { get; init; } = title;
    public State state { get; init; } = state;
    public Action action { get; init; } = action;
    public enum State
    {
        on,
        off,
        mixed,
    }

    public Coordinator makeCoordinator()
    {
        return new Coordinator(action: action);
    }

    public sealed class Coordinator : NSObject
    {
        public Action action;

        public Coordinator(Action action)
        {
            this.action = action;
        }

        public void click()
        {
            action();
        }
    }
}
