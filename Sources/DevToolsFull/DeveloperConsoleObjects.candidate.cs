// Generated from Sources/DevToolsFull/DeveloperConsoleObjects.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct ConsoleRemoteObject
{
    public string type;

    public string? subtype;

    public string? className;

    public string? description;

    public ConsoleValue? value;

    public string? objectId;

    public long? size;

    public ConsoleObjectPreview? preview;

    public ConsoleRemoteObject(string type, string? subtype = null, string? className = null, string? description = null, ConsoleValue? value = null, string? objectId = null, long? size = null, ConsoleObjectPreview? preview = null)
    {
        this.type = type;
        this.subtype = subtype;
        this.className = className;
        this.description = description;
        this.value = value;
        this.objectId = objectId;
        this.size = size;
        this.preview = preview;
    }

    public bool expandable
    {
        get
        {
            return (((objectId != null) && (((type == "object") || (type == "function")))) && (subtype != "null"));
        }
    }

    public bool isNode
    {
        get
        {
            return (subtype == "node");
        }
    }
}

internal record struct ConsoleObjectPreview
{
    public record struct Property(string name, string type, string? subtype = null, string? value = null, bool isInternal = false, ConsoleObjectPreview? valuePreview = null);

    public record struct Entry(ConsoleObjectPreview? key = null, ConsoleObjectPreview? value = null);

    public string type;

    public string? subtype;

    public string? description;

    public bool lossless;

    public bool overflow;

    public long? size;

    public List<Property> properties;

    public List<Entry> entries;

    public ConsoleObjectPreview(string type, string? subtype = null, string? description = null, bool lossless = true, bool overflow = false, long? size = null, List<Property> properties = new List<Property> {  }, List<Entry> entries = new List<Entry> {  })
    {
        this.type = type;
        this.subtype = subtype;
        this.description = description;
        this.lossless = lossless;
        this.overflow = overflow;
        this.size = size;
        this.properties = properties;
        this.entries = entries;
    }
}

internal record struct ConsoleProperty
{
    public string id
    {
        get
        {
            return name;
        }
    }

    public string name;

    public ConsoleRemoteObject? value;

    public bool getter = false;

    public bool enumerable = true;

    public bool isInternal = false;

    public bool wasThrown = false;

    public List<ConsoleEntry>? entries;

    public ConsoleProperty(string name, ConsoleRemoteObject? value = null, bool getter = false, bool enumerable = true, bool isInternal = false, bool wasThrown = false, List<ConsoleEntry>? entries = null)
    {
        this.name = name;
        this.value = value;
        this.getter = getter;
        this.enumerable = enumerable;
        this.isInternal = isInternal;
        this.wasThrown = wasThrown;
        this.entries = entries;
    }
}

internal record struct ConsoleEntry(ConsoleRemoteObject? key, ConsoleRemoteObject value);

internal record struct ConsoleCallFrame
{
    public string functionName;

    public string url;

    public long lineNumber;

    public long columnNumber;

    public bool asyncBoundary = false;

    public string? scriptID;

    public ConsoleCallFrame(string functionName, string url, long lineNumber, long columnNumber, bool asyncBoundary = false)
    {
        this.functionName = functionName;
        this.url = url;
        this.lineNumber = lineNumber;
        this.columnNumber = columnNumber;
        this.asyncBoundary = asyncBoundary;
    }

    public string name
    {
        get
        {
            return (functionName.isEmpty ? "(anonymous)" : functionName);
        }
    }

    public string location
    {
        get
        {
            return ConsoleFormat.location(url, line: lineNumber);
        }
    }
}

internal record struct ConsoleMessageDetails
{
    public string? source;

    public string? type;

    public long? column;

    public double? timestamp;

    public string? targetID;

    public List<ConsoleRemoteObject> parameters = new List<ConsoleRemoteObject> {  };

    public List<ConsoleCallFrame> stackTrace = new List<ConsoleCallFrame> {  };

    public ConsoleMessageDetails(string? source = null, string? type = null, long? column = null, double? timestamp = null, string? targetID = null, List<ConsoleRemoteObject> parameters = new List<ConsoleRemoteObject> {  }, List<ConsoleCallFrame> stackTrace = new List<ConsoleCallFrame> {  })
    {
        this.source = source;
        this.type = type;
        this.column = column;
        this.timestamp = timestamp;
        this.targetID = targetID;
        this.parameters = parameters;
        this.stackTrace = stackTrace;
    }
}

internal record struct ConsoleStyle
{
    public ConsoleColor? color;

    public ConsoleColor? background;

    public bool bold = false;

    public bool italic = false;

    public bool underline = false;

    public bool strikethrough = false;

    public double? fontSize;

    public bool padding = false;

    public bool monospaced = true;

    public ConsoleStyle()
    {
    }
}

internal record struct ConsoleColor
{
    public double red;

    public double green;

    public double blue;

    public double alpha;

    private static readonly Dictionary<string, (double, double, double)> named = new Dictionary<string, (double, double, double)> { ["black"] = (0, 0, 0), ["white"] = (255, 255, 255), ["red"] = (255, 0, 0), ["green"] = (0, 128, 0), ["blue"] = (0, 0, 255), ["yellow"] = (255, 255, 0), ["orange"] = (255, 165, 0), ["purple"] = (128, 0, 128), ["gray"] = (128, 128, 128), ["grey"] = (128, 128, 128), ["pink"] = (255, 192, 203), ["brown"] = (165, 42, 42), ["cyan"] = (0, 255, 255), ["aqua"] = (0, 255, 255), ["magenta"] = (255, 0, 255), ["fuchsia"] = (255, 0, 255), ["lime"] = (0, 255, 0), ["navy"] = (0, 0, 128), ["teal"] = (0, 128, 128), ["maroon"] = (128, 0, 0), ["olive"] = (128, 128, 0), ["silver"] = (192, 192, 192), ["gold"] = (255, 215, 0), ["indigo"] = (75, 0, 130), ["violet"] = (238, 130, 238), ["crimson"] = (220, 20, 60), ["coral"] = (255, 127, 80), ["salmon"] = (250, 128, 114), ["tomato"] = (255, 99, 71), ["orangered"] = (255, 69, 0), ["darkred"] = (139, 0, 0), ["darkgreen"] = (0, 100, 0), ["darkblue"] = (0, 0, 139), ["lightgray"] = (211, 211, 211), ["lightgrey"] = (211, 211, 211), ["darkgray"] = (169, 169, 169), ["darkgrey"] = (169, 169, 169), ["lightblue"] = (173, 216, 230), ["lightgreen"] = (144, 238, 144), ["hotpink"] = (255, 105, 180), ["deeppink"] = (255, 20, 147), ["skyblue"] = (135, 206, 235), ["steelblue"] = (70, 130, 180), ["royalblue"] = (65, 105, 225), ["dodgerblue"] = (30, 144, 255), ["rebeccapurple"] = (102, 51, 153), ["limegreen"] = (50, 205, 50), ["seagreen"] = (46, 139, 87), ["chocolate"] = (210, 105, 30), ["tan"] = (210, 180, 140), ["khaki"] = (240, 230, 140), ["beige"] = (245, 245, 220), ["ivory"] = (255, 255, 240), ["lavender"] = (230, 230, 250), ["turquoise"] = (64, 224, 208) };

    public ConsoleColor(double red, double green, double blue, double alpha = 1)
    {
        this.red = red;
        this.green = green;
        this.blue = blue;
        this.alpha = alpha;
    }
}

internal static class ConsoleFormat
{
    public static string location(string url, long? line)
    {
        var name = (new URL(@string: url).map((__swiftArg2_0) => (__swiftArg2_0.lastPathComponent.isEmpty ? ((__swiftArg2_0.host() ?? url)) : __swiftArg2_0.lastPathComponent)) ?? url);
        return (name + ((line.map((__swiftArg3_0) => $":{(__swiftArg3_0)}") ?? "")));
    }
}

internal record struct ConsoleTable
{
    public List<string> columns;

    public List<(string index, Dictionary<string, ConsoleTableCell> cells)> rows;
}

internal record struct ConsoleTableCell
{
    public string text;

    public string type;

    public ConsoleTableCell(string text, string type)
    {
        this.text = text;
        this.type = type;
    }
}

internal record struct ConsoleRow(DeveloperToolsSession.ConsoleLine line, long depth, bool opensGroup, bool collapsed, long count = 1, long copy = 0)
{
    public DeveloperToolsSession.ConsoleLine line { get; init; } = line;
    public long depth { get; init; } = depth;
    public bool opensGroup { get; init; } = opensGroup;
    public bool collapsed { get; init; } = collapsed;
    public string id
    {
        get
        {
            return ((copy == 0) ? line.id.uuidString : (line.id.uuidString + $"#{(copy)}"));
        }
    }
}

internal static class ConsoleLayout
{
    public static bool isGroupStart(DeveloperToolsSession.ConsoleLine line)
    {
        return ((line.details?.type == "startGroup") || (line.details?.type == "startGroupCollapsed"));
    }

    private static List<ConsoleRow> pruneEmptyGroups(List<ConsoleRow> rows, Func<DeveloperToolsSession.ConsoleLine, bool> passes)
    {
        var kept = new[] { ConsoleRow }();
        foreach (var row in rows.reversed())
        {
            if (row.opensGroup && (!row.collapsed) && (!passes)(row.line) && (((kept.last?.depth ?? (-1))) <= row.depth))
            {
                continue;
            }
            kept.append(row);
        }
        return kept.reversed();
    }

    public static string searchableText(DeveloperToolsSession.ConsoleLine line)
    {
        return ConsoleLineCache.shared.searchableText(line, () => ((argumentText(line) + " ") + ((line.url ?? ""))));
    }
}

internal record struct ConsoleMarker
{
    public readonly long count;

    public readonly Guid? first;

    public readonly Guid? last;

    public readonly Guid? repeated;

    public readonly long repeats;

    public ConsoleMarker(List<DeveloperToolsSession.ConsoleLine> lines)
    {
        count = lines.count;
        first = lines.first?.id;
        last = lines.last?.id;
        var sourced = lines.last(where: (__swiftArg13_0) => (__swiftArg13_0.details?.source != null));
        repeated = sourced?.id;
        repeats = (sourced?.repeatCount ?? 0);
    }
}

internal sealed class ConsoleLayoutMemo
{
    private record struct Key(ConsoleMarker marker, HashSet<ConsoleLevel> levels, string filter, HashSet<Guid> toggled, ConsoleSettings settings, ConsoleSidebarFilter sidebar)
    {
        public ConsoleMarker marker { get; init; } = marker;
        public HashSet<ConsoleLevel> levels { get; init; } = levels;
        public string filter { get; init; } = filter;
        public HashSet<Guid> toggled { get; init; } = toggled;
        public ConsoleSettings settings { get; init; } = settings;
        public ConsoleSidebarFilter sidebar { get; init; } = sidebar;
    }

    private Key? key;

    public List<ConsoleRow> rows = new List<ConsoleRow> {  };

    public long hidden = 0;

    private long revision = 0;

    private long findRevision = (-1);

    private string findQuery = "";

    private List<ConsoleFindMatch> found = new List<ConsoleFindMatch> {  };

    private ConsoleMarker? tallyMarker;

    private ConsoleMarker? issueMarker;

    private (long errors, long warnings) issues = (0, 0);

    public ConsoleTally tally(List<DeveloperToolsSession.ConsoleLine> lines)
    {
        var marker = new ConsoleMarker(lines);
        if ((marker != tallyMarker))
        {
            tallyMarker = marker;
            tallied = ConsoleSidebarFilter.tally(lines);
        }
        return tallied;
    }

    public (long errors, long warnings) issueCounts(List<DeveloperToolsSession.ConsoleLine> lines)
    {
        var marker = new ConsoleMarker(lines);
        if ((marker != issueMarker))
        {
            issueMarker = marker;
            issues = DeveloperIssueCounts.count(lines);
        }
        return issues;
    }
}

internal sealed class DeveloperConsoleStore : ObservableObject
{
    public Dictionary<string, List<ConsoleProperty>> properties = new Dictionary<string, List<ConsoleProperty>> {  };

    public string filter = "";

    public List<string> history = new List<string> {  };

    public bool keepsHistory = false;

    public ConsoleExecutionContext? context;

    public List<ConsoleExecutionContext> contexts = new List<ConsoleExecutionContext> {  };

    public Dictionary<string, string> errorStacks = new Dictionary<string, string> {  };

    public Dictionary<string, ConsoleNodeTree> nodeTrees = new Dictionary<string, ConsoleNodeTree> {  };

    public Dictionary<string, ConsoleCustomPreviewState> customHeaders = new Dictionary<string, ConsoleCustomPreviewState> {  };

    public Dictionary<string, ConsoleCustomBody> customBodies = new Dictionary<string, ConsoleCustomBody> {  };

    public Dictionary<string, long> deepExpansion = new Dictionary<string, long> {  };

    public bool findShown = false;

    public long findFocus = 0;

    public long promptFocus = 0;

    public string findQuery = "";

    public long? findIndex;

    public bool allSelected = false;

    public long followRequest = 0;

    public bool pinnedToBottom = true;

    public bool listActive = false;

    public Task<void, Never>? highlight;

    public bool showsSettings = false;

    public bool showsSidebar = false;

    public List<ConsoleLiveExpression> liveExpressions = new List<ConsoleLiveExpression> {  };

    public Guid? editingLive;

    public List<long> inspectedNodes = new List<long> {  };

    public void noteInspected(long node)
    {
        if (!((inspectedNodes.first != node)))
        {
            return;
        }
        inspectedNodes = new Array(((new[] { node } + inspectedNodes.filter)((__swiftArg14_0) => (__swiftArg14_0 != node))).prefix(5));
    }

    public void setProperties(List<ConsoleProperty> list, string @for, bool more)
    {
        properties[@for] = list;
        if (more)
        {
            truncated.insert(@for);
        }
        loading.remove(@for);
    }

    public void setErrorStack(string? stack, string @for)
    {
        errorStacks[@for] = (stack ?? "");
        loading.remove(("stack:" + @for));
    }

    public void setNodeTree(ConsoleNodeTree tree, string @for)
    {
        nodeTrees[@for] = tree;
        loading.remove(("node:" + @for));
    }

    public void expandRecursively(string key, long depth = 4)
    {
        expanded.insert(key);
        deepExpansion[key] = depth;
    }

    public void collapse(string key, bool recursively = false)
    {
        expanded = (recursively ? expanded.filter((__swiftArg15_0) => ((__swiftArg15_0 != key) && (!__swiftArg15_0.hasPrefix)((key + "/")))) : expanded.subtracting(new[] { key }));
        deepExpansion = deepExpansion.filter((__swiftArg16_0) => ((__swiftArg16_0.key != key) && (!__swiftArg16_0.key.hasPrefix)((key + "/"))));
    }

    public void toggle(string key, bool recursively)
    {
        if (expanded.contains(key))
        {
            collapse(key, recursively: recursively);
        }
        else
        {
            if (recursively)
            {
                expandRecursively(key);
            }
            else
            {
                expanded.insert(key);
            }
        }
    }

    public void remember(string expression)
    {
        var updated = ConsoleHistory.appending(expression, to: history);
        if ((updated != history))
        {
            history = updated;
        }
    }
}

partial class DeveloperToolsSession
{
    public static readonly long consoleLimit = 10_000;

    public void revealConsoleSource(string url, long? line)
    {
        revealSource(url: url, line: (line ?? 1));
    }
}
