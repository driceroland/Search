// Generated from Sources/DevToolsFull/DeveloperElementsEditing.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperElementsState : ObservableObject
{
    public Dictionary<long, string> layout = new Dictionary<long, string> {  };

    public List<LayoutContainer> containers = new List<LayoutContainer> {  };

    public List<RenderedFont> fonts = new List<RenderedFont> {  };

    public long? fontsNode;

    public Dictionary<long, List<string>> offClasses = new Dictionary<long, List<string>> {  };

    public Dictionary<long, HashSet<DOMBreakpoint>> breakpoints = new Dictionary<long, HashSet<DOMBreakpoint>> {  };

    public (long node, bool cut)? clipboard;

    public StyleEdit? styleEdit;

    public DeveloperToolsSession.StyleID? pendingSelector;

    public PendingName? pendingName;

    public string? requestedSidebar;

    public string? computedFilter;

    public StyleFlash? flash;

    public SourceOrder? sourceOrder;

    public Dictionary<long, List<List<string>?>> adoptedSheets = new Dictionary<long, List<List<string>?>> {  };

    public DeveloperDOMTreeModel.AdoptedSheet? adoptedSelection;

    public record struct SourceOrder(long node, long? shown = null, bool capped = false)
    {
        public long node { get; init; } = node;
    }

    public List<StyleChange> changes = new List<StyleChange> {  };

    private long flashSerial = 0;

    public record struct PageOverlay(long node, string kind)
    {
        public long node { get; init; } = node;
        public string kind { get; init; } = kind;
    }

    public record struct PendingName(long rule, DeveloperToolsSession.StyleID style, long index)
    {
        public long rule { get; init; } = rule;
        public DeveloperToolsSession.StyleID style { get; init; } = style;
        public long index { get; init; } = index;
    }

    public record struct StyleEdit
    {
        public readonly DeveloperToolsSession.StyleID style;

        public Field field;

        public string name = "";

        public string value = "";

        public string selector = "";

        public readonly List<DeveloperToolsSession.Detail> original;

        public List<DeveloperToolsSession.Detail> working;

        public List<DeveloperToolsSession.Detail> checkpoint;

        public bool written = false;

        public bool suggest = false;

        public long highlight = 0;

        public StyleEdit(DeveloperToolsSession.StyleID style, Field field, List<DeveloperToolsSession.Detail> properties, string selector)
        {
            this.style = style;
            this.field = field;
            original = properties;
            working = properties;
            checkpoint = properties;
            enter(field, selector: selector);
        }
    }

    public record struct StyleFlash(long rule, string name, long serial)
    {
        public long rule { get; init; } = rule;
        public string name { get; init; } = name;
        public long serial { get; init; } = serial;
    }

    public record struct StyleChange(string key, string selector, List<DeveloperToolsSession.Detail> original, List<DeveloperToolsSession.Detail> current)
    {
        public string key { get; init; } = key;
        public string selector { get; init; } = selector;
        public List<DeveloperToolsSession.Detail> original { get; init; } = original;
    }

    public record struct GridOptions(bool trackSizes = false, bool areaNames = false, bool extendedLines = false)
    {
        public enum Labels
        {
            hidden,
            numbers,
            names,
        }

        public static class LabelsRawValues
        {
            public static string RawValue(Labels value) => value switch
            {
                Labels.hidden => "Hide line labels",
                Labels.numbers => "Show line numbers",
                Labels.names => "Show line names",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }
    }

    public enum DOMBreakpoint
    {
        subtree,
        attribute,
        removal,
    }

    public static class DOMBreakpointRawValues
    {
        public static string RawValue(DOMBreakpoint value) => value switch
        {
            DOMBreakpoint.subtree => "subtree-modified",
            DOMBreakpoint.attribute => "attribute-modified",
            DOMBreakpoint.removal => "node-removed",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public Dictionary<string, List<string>> catalog = DeveloperElementsState.sharedCatalog;

    public List<string> propertyNames = DeveloperElementsState.sharedNames;

    private static Dictionary<string, List<string>> sharedCatalog = new Dictionary<string, List<string>> {  };

    private static List<string> sharedNames = new List<string> {  };

    public record struct LayoutContainer(long id, string kind, string label, bool showing, string? color = null)
    {
        public long id { get; init; } = id;
        public string kind { get; init; } = kind;
        public string label { get; init; } = label;
    }

    public record struct RenderedFont(string name, string? url, long glyphs, bool synthesized)
    {
        public string name { get; init; } = name;
        public string? url { get; init; } = url;
        public long glyphs { get; init; } = glyphs;
        public bool synthesized { get; init; } = synthesized;
        public string id
        {
            get
            {
                return (name + ((url ?? "")));
            }
        }

        public string origin
        {
            get
            {
                return ((url == null) ? "Local file" : "Network resource");
            }
        }
    }
}

partial class DeveloperToolsSession
{
    public enum CopyKind
    {
        outerHTML,
        selector,
        jsPath,
        styles,
        xpath,
        fullXPath,
        element,
    }

    public async Task<Any?> elementsBridge(string body, Dictionary<string, Any> arguments = new Dictionary<string, Any> {  })
    {
        return await bridge(((DeveloperElementsBridgeScript.source + "\n") + body), arguments);
    }

    public void undo()
    {
        history("DOM.undo");
    }

    public void redo()
    {
        history("DOM.redo");
    }

    public void copy(CopyKind kind, long of)
    {
        run(inCurrentDocument: true, (session) => { var text = await session.copyText(kind, of: of); Self.copyToPasteboard(text); });
    }

    public string copiedStyles(List<StyleRule>? rules = null)
    {
        List<string> lines = new List<string> {  };
        foreach (var rule in ((rules ?? matchedStyles)).reversed())
        {
            foreach (var property in rule.properties)
            {
                if ((rule.inherited && (!property.inheritable)))
                {
                    continue;
                }
                lines.append($"    {(property.name)}: {(property.value)}{((property.important ? " !important" : ""))};");
            }
        }
        return lines.joined(separator: "\n");
    }

    public void captureScreenshot(long id)
    {
        var host = (DevHost.isPrivate(web) ? null : address?.host());
        run(inCurrentDocument: true, (session) => { var data = await session.snapshot(id); DeveloperScreenshot.save(data, host: host); });
    }

    public static long? declaringRule(string name, List<StyleRule> @in)
    {
        var rules = @in.filter((__swiftArg13_0) => (!__swiftArg13_0.atRule));
        return (@in.first((__swiftArg14_0) => __swiftArg14_0.properties.contains((__swiftArg15_0) => (((__swiftArg15_0.name == name) && __swiftArg15_0.enabled) && (!__swiftArg15_0.overridden))))?.id ?? @in.first)((__swiftArg16_0) => __swiftArg16_0.properties.contains((__swiftArg17_0) => (__swiftArg17_0.name == name)))?.id;
    }

    public void showComputed(string name)
    {
        elements.computedFilter = name;
        elements.requestedSidebar = "Computed";
    }

    public void revealListener(EventListener listener)
    {
        if (!((!listener.url.isEmpty)))
        {
            return;
        }
        var link = listenerLink(listener);
        revealSource(url: link.url, line: (link.line ?? 1));
    }

    public (string url, long? line) listenerLink(EventListener listener)
    {
        return sourceMaps.linked(url: listener.url, line: listener.line.map((__swiftArg19_0) => (__swiftArg19_0 + 1)), column: listener.column.map((__swiftArg20_0) => (__swiftArg20_0 + 1)));
    }

    public void setPageOverlay(long id, string kind, bool on)
    {
    }

    public void refreshGridOverlays()
    {
        foreach (var container in elements.containers)
        {
            setOverlay(container.id, on: true);
        }
    }

    public record struct PropertyItem(string name, string value, string type, string? objectID, bool own)
    {
        public string name { get; init; } = name;
        public string value { get; init; } = value;
        public string type { get; init; } = type;
        public string? objectID { get; init; } = objectID;
        public bool own { get; init; } = own;
        public string id
        {
            get
            {
                return name;
            }
        }
    }

    public struct AccessibilityDetails
    {
        public struct NodeLink
        {
            public readonly long id;

            public readonly string role;

            public readonly string label;

            public string title
            {
                get
                {
                    var name = (role.isEmpty ? $"Node {(id)}" : role);
                    return (label.isEmpty ? name : $"{(name)} {(label)}");
                }
            }
        }

        public record struct Relation(string title, List<NodeLink> nodes)
        {
            public string title { get; init; } = title;
            public List<NodeLink> nodes { get; init; } = nodes;
            public string id
            {
                get
                {
                    return title;
                }
            }
        }

        public readonly Dictionary<string, Any> properties;

        public readonly List<NodeLink> ancestors;

        public readonly NodeLink? selected;

        public readonly List<NodeLink> children;

        public readonly List<Relation> relations;
    }
}
