// Generated from Sources/DevToolsFull/DeveloperConsoleLogic.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct ConsoleLink(Range<string.Index> range, string url, long? line, long? column)
{
    public Range<string.Index> range { get; init; } = range;
    public string url { get; init; } = url;
    public long? line { get; init; } = line;
    public long? column { get; init; } = column;
}

internal static class ConsoleHistory
{
    public static readonly long limit = 300;

    public static List<string> load()
    {
        return kept;
    }

    public static void save(List<string> history)
    {
        kept = new Array(history.suffix(limit));
    }
}

internal static class ConsoleScrollPin
{
    public static readonly double tolerance = 16;

    public static bool isAtBottom(double visibleMaxY, double contentHeight, double tolerance = tolerance)
    {
        return ((contentHeight - visibleMaxY) <= tolerance);
    }

    public static bool shouldFollow(bool pinned, bool ranCommand)
    {
        return (pinned || ranCommand);
    }
}

internal record struct ConsoleFindMatch(string row, long occurrence)
{
    public string row { get; init; } = row;
    public long occurrence { get; init; } = occurrence;
}

internal static class ConsoleFind
{
    public static long? step(long? current, long count, bool backwards)
    {
        if (!((count > 0)))
        {
            return null;
        }
        if (!((current is { } __swiftOptional5)))
        {
            return (backwards ? (count - 1) : 0);
        }
        return ((((((backwards ? (__swiftOptional5 - 1) : (__swiftOptional5 + 1))) % count) + count)) % count);
    }
}

internal record struct ConsoleExecutionContext
{
    public string id
    {
        get
        {
            return $"{((targetID ?? ""))}#{(contextID)}";
        }
    }

    public readonly long contextID;

    public readonly string? targetID;

    public readonly string name;

    public readonly string frameName;

    public readonly bool isTop;

    public readonly bool isContentScript;

    public readonly long depth;

    public bool isWorker = false;

    public string url = "";

    public ConsoleExecutionContext(long contextID, string? targetID, string name, string frameName, bool isTop, bool isContentScript, long depth, bool isWorker = false, string url = "")
    {
        this.contextID = contextID;
        this.targetID = targetID;
        this.name = name;
        this.frameName = frameName;
        this.isTop = isTop;
        this.isContentScript = isContentScript;
        this.depth = depth;
        this.isWorker = isWorker;
        this.url = url;
    }

    public string title
    {
        get
        {
            if (isContentScript)
            {
                return (name.isEmpty ? "Content script" : name);
            }
            if (isWorker)
            {
                return (name.isEmpty ? "worker" : name);
            }
            if (isTop)
            {
                return "top";
            }
            return (frameName.isEmpty ? ((name.isEmpty ? "iframe" : name)) : frameName);
        }
    }
}

internal record struct ConsoleNodeSummary
{
    public long type;

    public string name;

    public List<List<string>> attributes = new List<List<string>> {  };

    public string? text;

    public long children = 0;

    public ConsoleNodeSummary(long type, string name, List<List<string>> attributes = new List<List<string>> {  }, string? text = null, long children = 0)
    {
        this.type = type;
        this.name = name;
        this.attributes = attributes;
        this.text = text;
        this.children = children;
    }

    public bool isElement
    {
        get
        {
            return (type == 1);
        }
    }
}

internal record struct ConsoleNodeTree
{
    public record struct Child(ConsoleNodeSummary summary, ConsoleRemoteObject? @object)
    {
        public ConsoleNodeSummary summary { get; init; } = summary;
        public ConsoleRemoteObject? @object { get; init; } = @object;
    }

    public readonly ConsoleNodeSummary? summary;

    public readonly List<Child> children;

    public ConsoleNodeTree(ConsoleNodeSummary? summary, List<Child> children)
    {
        this.summary = summary;
        this.children = children;
    }
}

internal static class ConsoleNodeMarkup
{
    public enum Kind
    {
        punctuation,
        tag,
        attribute,
        value,
        text,
        comment,
    }

    public static readonly HashSet<string> voidElements = new[] { "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr" };
}
