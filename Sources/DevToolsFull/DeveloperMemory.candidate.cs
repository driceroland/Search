// Generated from Sources/DevToolsFull/DeveloperMemory.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperHeapSnapshot
{
    public readonly double timestamp;

    public readonly List<long> ids;

    public readonly List<long> sizes;

    public readonly List<long> classIndexes;

    public readonly List<long> flags;

    public readonly List<string> classNames;

    public readonly long root;

    public readonly List<long> dominators;

    public readonly List<long> retained;

    public readonly List<DeveloperHeapClass> classes;

    public readonly List<List<long>> instances;

    public readonly Dictionary<long, long> indexByID;

    public readonly long maxObjectID;

    private readonly List<long> retainerOffsets;

    private readonly List<long> retainerNodes;

    private readonly List<long> retainerLabels;

    private readonly List<long> childOffsets;

    private readonly List<long> childNodes;

    private readonly List<long> childLabels;

    private readonly List<string> edgeLabels;

    private readonly List<long> distances;

    public readonly bool hasElementSubtypes;

    public long totalSize
    {
        get
        {
            return ((root < retained.count) ? retained[root] : 0);
        }
    }

    public long nodeCount
    {
        get
        {
            return ids.count;
        }
    }

    private record struct ChromeProbe(Header snapshot) : Decodable
    {
        public Header snapshot { get; init; } = snapshot;
        public record struct Header(Meta meta) : Decodable
        {
            public Meta meta { get; init; } = meta;
            public record struct Meta(List<string> nodeFields) : Decodable
            {
                public List<string> nodeFields { get; init; } = nodeFields;
                public enum CodingKeys
                {
                    nodeFields,
                }

                public static class CodingKeysRawValues
                {
                    public static string RawValue(CodingKeys value) => value switch
                    {
                        CodingKeys.nodeFields => "node_fields",
                        _ => throw new ArgumentOutOfRangeException(nameof(value)),
                    };
                }
            }
        }
    }

    private record struct Raw(long? version, string? type, List<long> nodes, List<string> nodeClassNames, List<long> edges, List<string>? edgeTypes, List<string>? edgeNames) : Decodable
    {
        public long? version { get; init; } = version;
        public string? type { get; init; } = type;
        public List<long> nodes { get; init; } = nodes;
        public List<string> nodeClassNames { get; init; } = nodeClassNames;
        public List<long> edges { get; init; } = edges;
        public List<string>? edgeTypes { get; init; } = edgeTypes;
        public List<string>? edgeNames { get; init; } = edgeNames;
    }

    public static readonly long nodeFields = 4;

    public static readonly long edgeFields = 4;

    public static readonly long internalFlag = 1;

    public DeveloperHeapSnapshot(string json, double timestamp = 0)
    {
        this.init(data: new Data(json.utf8), timestamp: timestamp);
    }

    public static List<long> retainedSizes(List<long> sizes, List<long> dominators, List<long> order, long root)
    {
        var retained = sizes;
        foreach (var node in order)
        {
            var dominator = dominators[node];
            if ((dominator >= 0) && (dominator != node))
            {
                retained[dominator] += retained[node];
            }
        }
        return retained;
    }

    public bool isInternal(long node)
    {
        return ((flags[node] & Self.internalFlag) != 0);
    }

    private string edgeLabel(long label)
    {
        return (((label < 0) ? $"[{((~label))}]" : edgeLabels.indices.contains(label)) ? edgeLabels[label] : "Internal");
    }

    public bool hasRetainers(long node)
    {
        return ((ids.indices.contains(node) && (node != root)) && (retainerOffsets[node] < retainerOffsets[(node + 1)]));
    }

    public bool hasChildren(long node)
    {
        return (ids.indices.contains(node) && (childOffsets[node] < childOffsets[(node + 1)]));
    }

    public bool isReachable(long node)
    {
        return (distances.indices.contains(node) && (distances[node] >= 0));
    }

    public static readonly long retainerPageSize = 100;
}

internal struct DeveloperHeapAllocationProfile
{
    public record struct Collection(double start, double end, bool full)
    {
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public bool full { get; init; } = full;
    }

    public record struct Mark(double offset, double width, bool full)
    {
        public double offset { get; init; } = offset;
        public double width { get; init; } = width;
        public bool full { get; init; } = full;
    }

    public readonly DeveloperHeapSnapshot start;

    public readonly List<Collection> collections;

    public readonly List<DeveloperHeapClass> classes;

    public readonly List<List<long>> instances;

    public DeveloperHeapAllocationProfile(DeveloperHeapSnapshot start, DeveloperHeapSnapshot end, List<Collection> collections)
    {
        this.start = start;
        this.collections = collections;
        var @new = end.ids.map((__swiftArg5_0) => (start.indexByID[__swiftArg5_0] == null));
        (classes, instances) = DeveloperHeapSnapshot.summarize(classIndexes: end.classIndexes, names: end.classNames, sizes: end.sizes, retained: end.retained, dominators: end.dominators, root: end.root, including: @new);
    }
}

internal record struct DeveloperHeapRetainer(long id, long node, string label, long? distance)
{
    public long id { get; init; } = id;
    public long node { get; init; } = node;
    public string label { get; init; } = label;
    public long? distance { get; init; } = distance;
}

internal record struct DeveloperHeapRetainerRow(string id, string parent, long depth, DeveloperHeapRetainer? reference, bool expandable, bool expanded, long remaining)
{
    public string id { get; init; } = id;
    public string parent { get; init; } = parent;
    public long depth { get; init; } = depth;
    public DeveloperHeapRetainer? reference { get; init; } = reference;
    public bool expandable { get; init; } = expandable;
    public bool expanded { get; init; } = expanded;
    public long remaining { get; init; } = remaining;
}

internal record struct DeveloperHeapIDRange(long? after, long through)
{
    public long? after { get; init; } = after;
    public long through { get; init; } = through;
    public bool contains(long id)
    {
        return ((id <= through) && ((after.map((__swiftArg6_0) => (id > __swiftArg6_0)) ?? true)));
    }
}

internal record struct DeveloperHeapGrouping(List<DeveloperHeapClass> classes, List<List<long>> instances)
{
    public List<DeveloperHeapClass> classes { get; init; } = classes;
    public List<List<long>> instances { get; init; } = instances;
}

internal record struct DeveloperHeapClass(string name, long index, long count, long shallowSize, long retainedSize)
{
    public string name { get; init; } = name;
    public long index { get; init; } = index;
    public long count { get; init; } = count;
    public long shallowSize { get; init; } = shallowSize;
    public long retainedSize { get; init; } = retainedSize;
    public long id
    {
        get
        {
            return index;
        }
    }
}

internal record struct DeveloperHeapDelta(string name, long added = 0, long deleted = 0, long allocatedSize = 0, long freedSize = 0)
{
    public string name { get; init; } = name;
    public string id
    {
        get
        {
            return name;
        }
    }

    public long delta
    {
        get
        {
            return (added - deleted);
        }
    }

    public long sizeDelta
    {
        get
        {
            return (allocatedSize - freedSize);
        }
    }
}

internal record struct DeveloperHeapSort(bool ascending = false)
{
    public enum Column
    {
        name,
        count,
        shallow,
        retained,
    }
}

internal record struct DeveloperHeapDeltaSort(bool ascending = false)
{
    public enum Column
    {
        name,
        added,
        deleted,
        delta,
        allocated,
        freed,
        sizeDelta,
    }
}

internal struct DeveloperHeapGraph
{
    public readonly long count;

    public readonly List<long> successorOffsets;

    public readonly List<long> successors;

    public readonly List<long> predecessorOffsets;

    public readonly List<long> predecessors;

    public List<long> orderByRetainedNode(List<long> targets, List<long> values)
    {
        return Self.order(offsets: predecessorOffsets, keys: targets, values: values);
    }

    public List<long> orderBySource(List<long> sources, List<long> values)
    {
        return Self.order(offsets: successorOffsets, keys: sources, values: values);
    }
}

internal sealed class DeveloperMemory : ObservableObject
{
    public record struct Entry(long id, DeveloperHeapSnapshot snapshot, DeveloperHeapAllocationProfile? allocations, long objectGeneration, string? json = null, string? fileName = null, DeveloperHeapDetachedReport? detached = null)
    {
        public long id { get; init; } = id;
        public DeveloperHeapSnapshot snapshot { get; init; } = snapshot;
        public DeveloperHeapAllocationProfile? allocations { get; init; } = allocations;
        public long objectGeneration { get; init; } = objectGeneration;
        public string title
        {
            get
            {
                if ((fileName is { } __swiftOptional7))
                {
                    return __swiftOptional7;
                }
                if ((detached != null))
                {
                    return $"Detached elements {(id)}";
                }
                return ((allocations == null) ? $"Snapshot {(id)}" : $"Allocations {(id)}");
            }
        }

        public bool loaded
        {
            get
            {
                return (fileName != null);
            }
        }

        public bool canSave
        {
            get
            {
                return ((json != null) && (allocations == null));
            }
        }
    }

    public static readonly long loadedGeneration = (-1);

    private struct Boundary
    {
        public readonly double timestamp;

        public readonly string json;

        public DeveloperHeapSnapshot parse()
        {
            return new DeveloperHeapSnapshot(json: json, timestamp: timestamp);
        }
    }

    private record struct Recording(long serial, string? targetID, Boundary? start, bool stopping, List<DeveloperHeapAllocationProfile.Collection> collections)
    {
        public long serial { get; init; } = serial;
    }

    public List<Entry> snapshots = new List<Entry> {  };

    public long? selected;

    public string? progress;

    public bool recordingAllocations = false;

    public long objectGeneration = 0;

    public string? message;

    private long next = 1;

    private bool enabled = false;

    private Dictionary<long, Dictionary<long, List<DeveloperHeapRetainer>>> retainerCache = new Dictionary<long, Dictionary<long, List<DeveloperHeapRetainer>>> {  };

    private Dictionary<long, Dictionary<long, List<DeveloperHeapRetainer>>> childrenCache = new Dictionary<long, Dictionary<long, List<DeveloperHeapRetainer>>> {  };

    private Recording? recording;

    private long recordingSerial = 0;

    public bool tracking
    {
        get
        {
            return (recording != null);
        }
    }

    private Task<void, Never>? trackingCommand;

    public static DeveloperMemory store(DeveloperToolsSession @for)
    {
        return @for.memory;
    }

    public DeveloperMemory(DeveloperToolsSession session)
    {
        this.session = session;
    }

    public Entry? selectedEntry
    {
        get
        {
            return snapshots.first((__swiftArg8_0) => (__swiftArg8_0.id == selected));
        }
    }

    private void append(DeveloperHeapSnapshot snapshot, DeveloperHeapAllocationProfile? allocations = null, long generation, string? json = null, string? fileName = null, DeveloperHeapDetachedReport? detached = null)
    {
        var entry = new Entry(id: next, snapshot: snapshot, allocations: allocations, objectGeneration: generation, json: json, fileName: fileName, detached: detached);
        next += 1;
        snapshots.append(entry);
        selected = entry.id;
    }

    public static readonly long detachedProbeConcurrency = 16;

    private Dictionary<long, HashSet<long>> detachedNodesByEntry = new Dictionary<long, HashSet<long>> {  };

    private Dictionary<long, DeveloperHeapStringScan> stringsByEntry = new Dictionary<long, DeveloperHeapStringScan> {  };

    public record struct AllocationFilterOption(DeveloperHeapAllocationFilter filter, string title, DeveloperHeapIDRange? range)
    {
        public DeveloperHeapAllocationFilter filter { get; init; } = filter;
        public string title { get; init; } = title;
        public DeveloperHeapIDRange? range { get; init; } = range;
        public DeveloperHeapAllocationFilter id
        {
            get
            {
                return filter;
            }
        }
    }

    public void startAllocations()
    {
        if (!((progress == null) && (recording == null) && (session is { } __swiftOptional17) && __swiftOptional17.ready))
        {
            return;
        }
        message = null;
        progress = "Starting allocation recording…";
        recordingSerial += 1;
        var capture = new Recording(serial: recordingSerial);
        recording = capture;
        track("Heap.startTracking", capture: capture);
    }

    public void targetChanged()
    {
        invalidateObjectIDs();
        enabled = false;
        if ((recording != null))
        {
            failTracking("The inspected page changed before the recording finished.", resetBackend: false);
        }
    }

    public void invalidateObjectIDs()
    {
        objectGeneration += 1;
    }

    public void remove(long id)
    {
        snapshots.removeAll((__swiftArg21_0) => (__swiftArg21_0.id == id));
        retainerCache[id] = null;
        childrenCache[id] = null;
        detachedNodesByEntry[id] = null;
        stringsByEntry[id] = null;
        if ((selected == id))
        {
            selected = snapshots.last?.id;
        }
    }
}
