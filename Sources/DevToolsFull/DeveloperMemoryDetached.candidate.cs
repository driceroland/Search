// Generated from Sources/DevToolsFull/DeveloperMemoryDetached.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperHeapDOMProbe
{
    public readonly bool connected;

    public readonly string nodeName;

    public readonly string elementID;

    public readonly string classes;

    public DeveloperHeapDOMProbe(bool connected, string nodeName = "", string elementID = "", string classes = "")
    {
        this.connected = connected;
        this.nodeName = nodeName;
        this.elementID = elementID;
        this.classes = classes;
    }

    public static readonly string function = "function() {\n    try {\n        if (typeof this.isConnected !== \"boolean\" || typeof this.nodeType !== \"number\") return null;\n        if (this.isConnected) return {connected: true};\n        const element = this.nodeType === 1;\n        return {\n            connected: false,\n            name: String(this.nodeName || \"\"),\n            id: element ? String(this.id || \"\") : \"\",\n            classes: element && this.getAttribute ? String(this.getAttribute(\"class\") || \"\") : \"\"\n        };\n    } catch (e) { return null; }\n}";

    public string description
    {
        get
        {
            return Self.describe(nodeName: nodeName, id: elementID, classes: classes);
        }
    }
}

internal record struct DeveloperHeapDetachedGroup(string description, List<long> nodes, long retainedSize)
{
    public string description { get; init; } = description;
    public List<long> nodes { get; init; } = nodes;
    public long retainedSize { get; init; } = retainedSize;
    public string id
    {
        get
        {
            return description;
        }
    }

    public long count
    {
        get
        {
            return nodes.count;
        }
    }
}

internal record struct DeveloperHeapDetachedReport(List<DeveloperHeapDetachedGroup> groups, long @checked, long candidates)
{
    public List<DeveloperHeapDetachedGroup> groups { get; init; } = groups;
    public long @checked { get; init; } = @checked;
    public long candidates { get; init; } = candidates;
    public long detachedCount
    {
        get
        {
            return groups.reduce(0, (__swiftArg1_0, __swiftArg1_1) => (__swiftArg1_0 + __swiftArg1_1.count));
        }
    }

    public bool truncated
    {
        get
        {
            return (@checked < candidates);
        }
    }
}
