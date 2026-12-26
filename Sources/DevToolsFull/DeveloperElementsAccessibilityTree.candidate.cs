// Generated from Sources/DevToolsFull/DeveloperElementsAccessibilityTree.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperAccessibilityTree : ObservableObject
{
    public record struct Node(long id, string role, string name, long childCount)
    {
        public long id { get; init; } = id;
        public string role { get; init; } = role;
        public string name { get; init; } = name;
        public long childCount { get; init; } = childCount;
    }

    public record struct Row(Node node, long depth)
    {
        public Node node { get; init; } = node;
        public long depth { get; init; } = depth;
        public long id
        {
            get
            {
                return node.id;
            }
        }
    }

    public List<Node> roots = new List<Node> {  };

    public Dictionary<long, List<Node>> children = new Dictionary<long, List<Node>> {  };

    public bool loading = false;

    private long generation = 0;

    public static readonly long rowLimit = 5000;

    public List<Row> rows
    {
        get
        {
            return Self.rows(roots: roots, children: children, expanded: expanded);
        }
    }

    public void toggle(long id, DeveloperToolsSession session)
    {
        if (expanded.contains(id))
        {
            expanded.remove(id);
        }
        else
        {
            new Task(() => await open(id, session));
        }
    }

    public async Task open(long id, DeveloperToolsSession session)
    {
        var current = generation;
        if ((children[id] == null))
        {
            var found = await session.accessibilityTreeChildren(of: id);
            if (!((current == generation)))
            {
                return;
            }
            children[id] = found;
        }
        expanded.insert(id);
    }
}

internal struct DeveloperAccessibilityTreeView : View
{
    public DeveloperAccessibilityTreeView() { }

    public DeveloperToolsSession session;
}
