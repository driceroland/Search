// Generated from Sources/DevToolsFull/DeveloperDOMTreeModel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperDOMTreeModel : ObservableObject
{
    public record struct Row(DeveloperToolsSession.DOMNode node, long depth, bool expanded, string? inline = null, AdoptedSheet? sheet = null)
    {
        public DeveloperToolsSession.DOMNode node { get; init; } = node;
        public long depth { get; init; } = depth;
        public bool expanded { get; init; } = expanded;
        public long id
        {
            get
            {
                return (sheet?.id ?? node.id);
            }
        }

        public bool expandable
        {
            get
            {
                return (sheet.map((__swiftArg1_0) => (__swiftArg1_0.index == null)) ?? (((node.count > 0) && (inline == null))));
            }
        }
    }

    public record struct AdoptedSheet(long root, long? index, List<string>? rules = null)
    {
        public long root { get; init; } = root;
        public long? index { get; init; } = index;
        public string label
        {
            get
            {
                if (!((index is { } __swiftOptional2)))
                {
                    return "#adopted-style-sheets";
                }
                if (!((rules is { } __swiftOptional3)))
                {
                    return $"<style> sheet {((__swiftOptional2 + 1))}, rules not readable";
                }
                return (("<style>" + String)(DeveloperToolsSession.DOMNode.collapsed(__swiftOptional3.joined(separator: " ")).prefix(400)) + "</style>");
            }
        }
    }

    public List<Row> rows = new List<Row> {  };

    public Dictionary<long, long> index = new Dictionary<long, long> {  };

    public long revision = 0;

    public long deepest = 0;

    public (long depth, long columns) widest = (0, 0);

    public long rebuilds = 0;

    public static readonly long rowLimit = 250_000;

    public static readonly long depthLimit = 400;

    private AnyCancellable? subscription;

    private Dictionary<long, (LineKey key, AttributedString text)> lines = new Dictionary<long, (LineKey key, AttributedString text)> {  };

    public DeveloperDOMTreeModel(DeveloperToolsSession? session)
    {
        attach(session);
    }

    private long? adoptedRevision;

    public enum Move
    {
        up,
        down,
        home,
        end,
        pageUp,
        pageDown,
    }

    public record struct LineKey(long type, string name, string? kind, string text, List<string> attributes, string? inline)
    {
        public long type { get; init; } = type;
        public string name { get; init; } = name;
        public string? kind { get; init; } = kind;
        public string text { get; init; } = text;
        public List<string> attributes { get; init; } = attributes;
        public string? inline { get; init; } = inline;
    }

    public static string? closedTag(Row @for)
    {
        if (!((@for.node.type == 1) && (@for.node.pseudoType == null) && @for.expandable && (!@for.expanded)))
        {
            return null;
        }
        return $"</{(@for.node.name)}>";
    }
}

internal record struct DeveloperDOMRowActions(Action<DeveloperToolsSession.DOMNode> toggle, Action<long> select, Action<long?> hover, Action<long, bool> overlay, Action<long, DeveloperToolsSession.DOMNode, bool> drop, Action<long, bool> target);

internal record struct DeveloperDOMIssueWave(List<DeveloperIssueMark> marks, Action<string> open) : View
{
    public List<DeveloperIssueMark> marks { get; init; } = marks;
    public Action<string> open { get; init; } = open;
    private bool hovering = false;

    private bool shown = false;
}

internal record struct DeveloperDOMBadge(string name) : View
{
    public string name { get; init; } = name;
}

internal record struct DeveloperDOMAnchorBadge(string name, Action action) : View
{
    public string name { get; init; } = name;
    public Action action { get; init; } = action;
}

internal record struct DeveloperDOMOverlayBadge(string name, bool on, Action action) : View
{
    public string name { get; init; } = name;
    public bool on { get; init; } = on;
    public Action action { get; init; } = action;
}

internal static class DeveloperDOMRowCounter
{
    public static long rendered = 0;
}

internal record struct DeveloperDOMRowWidth(long depth, bool wraps, double width) : ViewModifier
{
    public long depth { get; init; } = depth;
    public bool wraps { get; init; } = wraps;
    public double width { get; init; } = width;
}
