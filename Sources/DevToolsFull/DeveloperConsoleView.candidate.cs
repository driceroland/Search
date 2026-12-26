// Generated from Sources/DevToolsFull/DeveloperConsoleView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperConsoleView : View
{
    public DeveloperToolsSession session;

    public View body
    {
        get
        {
            return new DeveloperConsoleContent(session: session, store: session.consoleStore);
        }
    }
}

private struct DeveloperConsoleContent : View
{
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    public DeveloperDebugger debugger;

    private bool findFocused;

    public DeveloperConsoleContent(DeveloperToolsSession session, DeveloperConsoleStore store)
    {
        this.session = session;
        this.store = store;
        this.debugger = session.debugger;
    }

    private void step(List<ConsoleFindMatch> matches, bool backwards)
    {
        store.findIndex = ConsoleFind.step(store.findIndex, count: matches.count, backwards: backwards);
    }

    private void closeFind()
    {
        store.findShown = false;
        store.findIndex = null;
    }
}

private struct ConsoleSidebarView : View
{
    public ConsoleSidebarView() { }

    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;
}

private struct ConsoleLiveExpressionsView : View
{
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private Guid? focused;
}

internal record struct ConsoleRowFind(string query, long? current)
{
    public string query { get; init; } = query;
    public long? current { get; init; } = current;
}

internal static class ConsoleRowContent
{
    public static List<ConsoleSegment> segments(DeveloperToolsSession.ConsoleLine line)
    {
        return ConsoleLineCache.shared.segments(line, () => build(line));
    }

    public static string displayText(DeveloperToolsSession.ConsoleLine line)
    {
        if (((line.details?.type == "clear") || (line.details?.type == "navigation")))
        {
            return line.text;
        }
        return ConsoleLineCache.shared.displayText(line, () => ConsoleFormat.plain(segments(line)));
    }
}

private record struct ConsoleMessageRow(ConsoleRow row, ConsoleRowFind? find = null) : View
{
    public ConsoleRow row { get; init; } = row;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private bool hovering = false;

    private DeveloperToolsSession.ConsoleLine line
    {
        get
        {
            return row.line;
        }
    }

    private ConsoleMessageDetails? details
    {
        get
        {
            return line.details;
        }
    }

    private bool isWarning
    {
        get
        {
            return (line.level == "warning");
        }
    }

    private bool isError
    {
        get
        {
            return (line.level == "error");
        }
    }

    private List<ConsoleSegment> segments
    {
        get
        {
            return ConsoleRowContent.segments(line);
        }
    }

    private ConsoleRemoteObject? nodeRoot
    {
        get
        {
            return ConsoleRowContent.nodeRoot(line);
        }
    }

    private List<ConsoleRemoteObject> objects
    {
        get
        {
            return ConsoleRowContent.objects(line, store: store);
        }
    }

    private ConsoleRemoteObject? hoverNode
    {
        get
        {
            return details?.parameters.first((__swiftArg7_0) => (__swiftArg7_0.isNode && (__swiftArg7_0.objectId != null)));
        }
    }

    private bool stackOpen
    {
        get
        {
            return (((details?.type == "trace")) != store.expandedStacks.contains(line.id));
        }
    }

    private string objectKey
    {
        get
        {
            return line.id.uuidString;
        }
    }

    private DeveloperWorker? worker
    {
        get
        {
            return session.worker(details?.targetID);
        }
    }

    private bool open
    {
        get
        {
            if (row.opensGroup)
            {
                return (!row.collapsed);
            }
            if ((!objects.isEmpty))
            {
                return store.expanded.contains(objectKey);
            }
            return ((!stack.isEmpty) && stackOpen);
        }
    }

    private Color textColor
    {
        get
        {
            if (isError)
            {
                return ConsoleTheme.errorText;
            }
            if (isWarning)
            {
                return ConsoleTheme.warningText;
            }
            return ((line.level == "debug") ? ConsoleTheme.verbose : Palette.ink);
        }
    }

    private Color backgroundColor
    {
        get
        {
            if (store.allSelected)
            {
                return ConsoleTheme.selection;
            }
            if (isError)
            {
                return ConsoleTheme.errorBackground;
            }
            return (isWarning ? ConsoleTheme.warningBackground : Color.clear);
        }
    }

    private Color borderColor
    {
        get
        {
            if (isError)
            {
                return ConsoleTheme.errorBorder;
            }
            return (isWarning ? ConsoleTheme.warningBorder : DeveloperToolsStyle.rule.opacity(0.6));
        }
    }

    private bool hasDisclosure
    {
        get
        {
            return ((row.opensGroup || (!objects.isEmpty)) || (!stack.isEmpty));
        }
    }

    private void toggle(bool recursively = false)
    {
        if (row.opensGroup)
        {
            store.toggledGroups.formSymmetricDifference(new[] { line.id });
        }
        else
        {
            if ((!objects.isEmpty))
            {
                if (store.expanded.contains(objectKey))
                {
                    store.collapse(objectKey, recursively: recursively);
                }
                else
                {
                    store.expanded.insert(objectKey);
                    if ((objects.count == 1))
                    {
                        if (recursively)
                        {
                            store.deepExpansion[(objectKey + "/0")] = 4;
                        }
                        session.loadConsoleProperties(objects[0], targetID: details?.targetID);
                    }
                    else
                    {
                        if (recursively)
                        {
                            foreach (var index in objects.indices)
                            {
                                store.expandRecursively((objectKey + $"/{(index)}"));
                            }
                        }
                    }
                }
                if ((!stack.isEmpty))
                {
                    store.expandedStacks.formSymmetricDifference(new[] { line.id });
                }
            }
            else
            {
                store.expandedStacks.formSymmetricDifference(new[] { line.id });
            }
        }
    }

    public static bool isSource(string url)
    {
        return (((!url.isEmpty) && (url != "undefined")) && (url != "[native code]"));
    }
}

internal static class ConsoleText
{
    public static long? nodeIndex(Uri url)
    {
        if (!((url.scheme == "search-console") && (url.host() == "node")))
        {
            return null;
        }
        return checked((long)(url.lastPathComponent));
    }
}

internal record struct ConsoleDisclosure(bool open, Action action) : View
{
    public bool open { get; init; } = open;
    public Action action { get; init; } = action;
}

private record struct ConsoleObjectChildren(ConsoleRemoteObject @object, string? targetID, string key, long depth, List<string> path) : View
{
    public ConsoleRemoteObject @object { get; init; } = @object;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;
}

internal record struct ConsoleValueLine(string? name, ConsoleRemoteObject @object, string? targetID, string key, long depth, bool dimmed, bool thrown, List<string> path, ConsoleRemoteObject? parent) : View
{
    public string? name { get; init; } = name;
    public ConsoleRemoteObject @object { get; init; } = @object;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private bool open
    {
        get
        {
            return store.expanded.contains(key);
        }
    }

    private void toggle(bool recursively)
    {
        var wasOpen = open;
        store.toggle(key, recursively: recursively);
        if ((!wasOpen))
        {
            session.loadConsoleProperties(@object, targetID: targetID);
        }
    }

    private View menu
    {
        get
        {
            new Button("Copy value", () => session.copyConsoleObject(@object, targetID: targetID));
            if ((@object.type == "function") && (@object.objectId != null))
            {
                new Button("Show function definition", () => session.showConsoleFunctionDefinition(@object, targetID: targetID));
            }
            if ((!path.isEmpty))
            {
                new Button("Copy property path", () => DeveloperToolsSession.copyToPasteboard(ConsolePropertyPath.format(path)));
            }
            if (((@object.objectId != null) || (((parent?.objectId != null) && (name != null)))))
            {
                new Button("Store as global variable", () => session.storeConsolePropertyAsGlobal(@object, name: (name ?? ""), parent: parent, targetID: targetID));
            }
            if (@object.isNode)
            {
                new Divider();
                new Button("Reveal in Elements panel", () => session.revealConsoleNode(@object, targetID: targetID));
            }
            if (@object.expandable)
            {
                new Divider();
                new Button("Expand recursively", () => { store.expandRecursively(key); session.loadConsoleProperties(@object, targetID: targetID); });
                new Button("Collapse children", (__swiftArg23_0) => { store.expanded = store.expanded.filter((__swiftArg24_0) => (!__swiftArg24_0.hasPrefix)((key + "/"))); store.deepExpansion = store.deepExpansion.filter((__swiftArg25_0) => ((__swiftArg25_0.key != key) && (!__swiftArg25_0.key.hasPrefix)((key + "/")))); });
            }
        }
    }
}

private record struct ConsoleEntriesLine(List<ConsoleEntry> entries, string? targetID, string key, long depth) : View
{
    public List<ConsoleEntry> entries { get; init; } = entries;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;
}

private record struct ConsoleTableView(ConsoleTable table) : View
{
    public ConsoleTable table { get; init; } = table;
}

private struct ConsoleStackView : View
{
    public DeveloperToolsSession session;

    private DeveloperDebugger debugger;

    public readonly List<ConsoleCallFrame> frames;

    private bool showIgnored = false;

    public ConsoleStackView(DeveloperToolsSession session, List<ConsoleCallFrame> frames)
    {
        this.session = session;
        debugger = session.debugger;
        this.frames = frames;
    }

    private bool isIgnored(ConsoleCallFrame frame)
    {
        if (!((!frame.url.isEmpty)))
        {
            return false;
        }
        if (debugger.isIgnored(frame.url))
        {
            return true;
        }
        var link = session.sourceMaps.linked(url: frame.url, line: frame.lineNumber, column: frame.columnNumber);
        return ((link.url != frame.url) && debugger.isIgnored(link.url));
    }
}

private record struct ConsoleErrorStackView(ConsoleRemoteObject @object, string? targetID) : View
{
    public ConsoleRemoteObject @object { get; init; } = @object;
    public string? targetID { get; init; } = targetID;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;
}

private record struct ConsoleNodeLine(ConsoleRemoteObject? @object, ConsoleNodeSummary? summary, string? targetID, string key, long depth) : View
{
    public ConsoleRemoteObject? @object { get; init; } = @object;
    public ConsoleNodeSummary? summary { get; init; } = summary;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private ConsoleNodeTree? tree
    {
        get
        {
            return @object?.objectId.flatMap((__swiftArg30_0) => store.nodeTrees[__swiftArg30_0]);
        }
    }

    private ConsoleNodeSummary? info
    {
        get
        {
            return (summary ?? tree?.summary);
        }
    }

    private bool open
    {
        get
        {
            return store.expanded.contains(key);
        }
    }

    private bool canOpen
    {
        get
        {
            return (((@object?.objectId != null) && (((info?.children ?? 0)) > 0)) && (depth < 40));
        }
    }

    private void toggle()
    {
        var wasOpen = open;
        store.toggle(key, recursively: false);
        if ((!wasOpen) && (@object is { } __swiftOptional31))
        {
            session.loadConsoleNodeTree(__swiftOptional31, targetID: targetID);
        }
    }

    private AttributedString markup(bool open)
    {
        if (!((info is { } __swiftOptional32)))
        {
            var text = new AttributedString((@object?.description ?? "node"));
            text.foregroundColor = ConsoleTheme.tag;
            return text;
        }
        return styled(ConsoleNodeMarkup.opening(__swiftOptional32, open: open));
    }
}

private record struct ConsoleListMonitor(Action<bool> pinned, Action<bool> mouseDown, Func<NSEvent, bool> key) : NSViewRepresentable
{
    public MonitorView makeNSView(Context context)
    {
        var view = new MonitorView();
        update(view);
        return view;
    }

    public void updateNSView(MonitorView view, Context context)
    {
        update(view);
    }

    private void update(MonitorView view)
    {
        view.pinned = pinned;
        view.mouseDown = mouseDown;
        view.key = key;
    }

    public sealed class MonitorView : NSView
    {
        private NSObjectProtocol? observer;

        private Any? monitor;

        private bool lastPinned = true;

        private bool menuShown = false;

        private void stop()
        {
            if ((observer is { } __swiftOptional34))
            {
                NotificationCenter.@default.removeObserver(__swiftOptional34);
            }
            if ((monitor is { } __swiftOptional35))
            {
                NSEvent.removeMonitor(__swiftOptional35);
            }
            observer = null;
            monitor = null;
        }
    }
}

internal record struct ConsoleMenuAnchor(AnyView items) : NSViewRepresentable
{
    public AnchorView makeNSView(Context context)
    {
        return new AnchorView();
    }

    public void updateNSView(AnchorView view, Context context)
    {
        view.items = items;
    }

    public sealed class AnchorView : NSView
    {
        public AnyView? items;
    }
}

internal record struct DeveloperConsoleHistoryCursor(long? index, string draft, Dictionary<long, string> edits)
{
    public string? move(long offset, string from, List<string> @in)
    {
        if (!((!@in.isEmpty)))
        {
            return null;
        }
        if ((index is { } __swiftOptional37) && @in.indices.contains(__swiftOptional37))
        {
            edits[__swiftOptional37] = ((from == @in[__swiftOptional37]) ? null : from);
        }
        else
        {
            draft = from;
        }
        var next = Math.Min(@in.count, Math.Max(0, (((index ?? @in.count)) + offset)));
        index = ((next == @in.count) ? null : next);
        return (index.map((__swiftArg38_0) => (edits[__swiftArg38_0] ?? @in[__swiftArg38_0])) ?? draft);
    }
}

private struct ConsolePrompt : View
{
    public ConsolePrompt() { }

    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private string text = "";

    private double height = 15;

    private string? eager;

    private List<string> suggestions = new List<string> {  };

    private string prefix = "";

    private long selection = 0;

    private Task<void, Never>? lookup;

    private long focusToken = 0;

    private string? accept;

    private bool caretAtEnd = true;

    private long externalEdits = 0;

    public static readonly long listLimit = 50;

    private static readonly long visibleRows = 8;

    private static readonly double rowHeight = 17;

    private List<string> shown
    {
        get
        {
            return new Array(suggestions.prefix(Self.listLimit));
        }
    }

    public static readonly string historyMark = "\u0001";
}

private record struct ConsolePromptEditor(long focusToken, long externalEdits, string ghost, Func<Key, bool> keys, Action<string, bool, bool> changed) : NSViewRepresentable
{
    public string text;

    public double height;

    public string? accept;

    public Coordinator makeCoordinator()
    {
        return new Coordinator(this);
    }

    public sealed class PromptTextView : NSTextView
    {
        public string ghost = "";

        private TimeInterval lastKey = 0;
    }

    public sealed class Coordinator : NSObject, NSTextViewDelegate
    {
        public ConsolePromptEditor parent;

        public long focusToken = (-1);

        public long externalEdits = 0;

        public Coordinator(ConsolePromptEditor parent)
        {
            this.parent = parent;
        }
    }
}
