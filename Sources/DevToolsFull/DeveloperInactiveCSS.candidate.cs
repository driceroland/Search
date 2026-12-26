// Generated from Sources/DevToolsFull/DeveloperInactiveCSS.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperInactiveCSS
{
    public record struct Context
    {
        public string tag;

        public bool svgShape = false;

        public Dictionary<string, string> computed;

        public Dictionary<string, string> parent = new Dictionary<string, string> {  };

        public static readonly HashSet<string> fields = new[] { "display", "position", "float", "overflow", "overflow-x", "column-count", "column-width" };

        public Context(string tag, bool svgShape = false, Dictionary<string, string> computed, Dictionary<string, string> parent = new Dictionary<string, string> {  })
        {
            this.tag = tag.lowercased();
            this.svgShape = svgShape;
            this.computed = computed.filter((__swiftArg1_0) => Self.fields.contains(__swiftArg1_0.key));
            this.parent = parent.filter((__swiftArg2_0) => Self.fields.contains(__swiftArg2_0.key));
        }
    }

    public static readonly HashSet<string> replaced = new[] { "img", "input", "video", "canvas", "iframe", "embed", "object", "select", "textarea", "button", "svg", "audio", "meter", "progress", "picture", "model" };

    public static readonly HashSet<string> flexContainer = new[] { "flex-direction", "flex-flow", "flex-wrap" };

    public static readonly HashSet<string> gridContainer = new[] { "grid-template", "grid-template-columns", "grid-template-rows", "grid-template-areas", "grid-auto-columns", "grid-auto-rows", "grid-auto-flow" };

    public static readonly HashSet<string> flexOrGridContainer = new[] { "justify-content", "align-items" };

    public static readonly HashSet<string> gaps = new[] { "gap", "row-gap", "column-gap", "grid-gap", "grid-row-gap", "grid-column-gap" };

    public static readonly HashSet<string> flexItem = new[] { "flex", "flex-basis", "flex-grow", "flex-shrink" };

    public static readonly HashSet<string> gridItem = new[] { "grid-area", "grid-column", "grid-row", "grid-column-start", "grid-column-end", "grid-row-start", "grid-row-end" };

    public static readonly HashSet<string> flexOrGridItem = new[] { "order", "align-self" };

    public static readonly HashSet<string> offsets = new[] { "top", "right", "bottom", "left", "inset", "inset-block", "inset-inline", "inset-block-start", "inset-block-end", "inset-inline-start", "inset-inline-end" };

    public static readonly HashSet<string> multicolContainer = new[] { "column-fill", "column-rule", "column-rule-color", "column-rule-style", "column-rule-width" };

    public static readonly HashSet<string> margins = new[] { "margin", "margin-top", "margin-right", "margin-bottom", "margin-left" };

    public static readonly HashSet<string> paddings = new[] { "padding", "padding-top", "padding-right", "padding-bottom", "padding-left" };

    public static readonly HashSet<string> tableParts = new[] { "table-row", "table-row-group", "table-header-group", "table-footer-group", "table-column", "table-column-group" };

    public static bool isFlex(string display)
    {
        return display.contains("flex");
    }

    public static bool isGrid(string display)
    {
        return display.contains("grid");
    }

    private static bool isMulticol(Context context)
    {
        var count = context.own("column-count");
        var width = context.own("column-width");
        return ((((!count.isEmpty) && (count != "auto"))) || (((!width.isEmpty) && (width != "auto"))));
    }

    private static string own(string reason, string value, string prevents, string fix)
    {
        return $"The {(reason)}: {(value)} property prevents {(prevents)} from having an effect. {(fix)}";
    }

    private static string parent(string reason, string value, string prevents, string fix)
    {
        return $"The {(reason)}: {(value)} property of the parent element prevents {(prevents)} from having an effect. {(fix)}";
    }
}
