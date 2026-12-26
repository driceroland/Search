// Generated from Sources/DevToolsFull/DeveloperApplicationTree.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperApplicationTree(string? origin, List<string> origins, List<Database> databases, List<string> caches, DeveloperFrameNode? frame)
{
    public record struct ObjectStore(string name, List<string> indexes)
    {
        public string name { get; init; } = name;
        public List<string> indexes { get; init; } = indexes;
    }

    public record struct Database(string name, List<ObjectStore> stores)
    {
        public string name { get; init; } = name;
        public List<ObjectStore> stores { get; init; } = stores;
    }
}

internal record struct DeveloperFrameNode(string id, string url, string origin, string? name, string mimeType, bool secure, long depth, List<Resource> resources, List<DeveloperFrameNode> children)
{
    public string id { get; init; } = id;
    public string url { get; init; } = url;
    public string origin { get; init; } = origin;
    public string? name { get; init; } = name;
    public string mimeType { get; init; } = mimeType;
    public bool secure { get; init; } = secure;
    public long depth { get; init; } = depth;
    public record struct Resource(string url, string type, string mimeType)
    {
        public string url { get; init; } = url;
        public string type { get; init; } = type;
        public string mimeType { get; init; } = mimeType;
    }

    public string title
    {
        get
        {
            return ((depth == 0) ? "top" : ((name ?? (new URL(@string: url)?.host() ?? "iframe"))));
        }
    }

    public record struct ResourceGroup(string title, List<Resource> resources)
    {
        public string title { get; init; } = title;
        public List<Resource> resources { get; init; } = resources;
    }
}

internal record struct DeveloperApplicationSidebar(DeveloperApplicationTree tree, List<DeveloperWorker> workers, Action<DeveloperApplicationQuery> choose) : View
{
    public DeveloperApplicationTree tree { get; init; } = tree;
    public Action<DeveloperApplicationQuery> choose { get; init; } = choose;
    public DeveloperApplicationQuery query;

    private HashSet<string> expanded = new[] { "frame:top" };

    private void toggle(string key)
    {
        if (expanded.contains(key))
        {
            expanded.remove(key);
        }
        else
        {
            expanded.insert(key);
        }
    }
}
