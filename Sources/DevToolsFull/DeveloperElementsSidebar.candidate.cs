// Generated from Sources/DevToolsFull/DeveloperElementsSidebar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperStylesPane(long node) : View
{
    public long node { get; init; } = node;
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;

    private string filter = "";

    private Pane? pane;

    private string newClass = "";

    private (long node, DeveloperStyleContrast? value)? contrast;

    private long emulation = 0;

    private enum Pane
    {
        states,
        classes,
    }

    public record struct ShownRule(DeveloperToolsSession.StyleRule rule, List<long> shown, bool opensSection)
    {
        public DeveloperToolsSession.StyleRule rule { get; init; } = rule;
        public List<long> shown { get; init; } = shown;
        public bool opensSection { get; init; } = opensSection;
    }

    private bool matches(string text)
    {
        return DeveloperStyleFilter.matches(text, filter);
    }
}

internal record struct DeveloperComputedPane(long node) : View
{
    public long node { get; init; } = node;
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;

    private bool showAll = false;

    private bool group = false;

    private string filter = "";

    private string? exact;

    private string? hovered;
}

internal struct DeveloperBoxModel : View
{
    public DeveloperBoxModel() { }

    public DeveloperToolsSession session;

    private string? editing;

    private string draft = "";

    private bool written = false;

    private List<string> hovered = new List<string> {  };

    private bool positioned(string position)
    {
        return ((position != "static") && (!position.isEmpty));
    }

    private void start(string property)
    {
        draft = firstDraft(property);
        written = false;
        editing = property;
    }

    private string firstDraft(string property)
    {
        return ((display(property) == "-") ? "0" : display(property));
    }

    private string value(string name)
    {
        return (session.styles.first((__swiftArg6_0) => (__swiftArg6_0.name == name))?.value ?? "");
    }

    private void commit(string property)
    {
        if (!((editing == property)))
        {
            return;
        }
        editing = null;
        var typed = Self.typed(draft);
        var stepped = written;
        written = false;
        if (!((stepped || (typed != value(property)))))
        {
            return;
        }
        session.setInlineValue(property, typed);
    }
}

internal struct DeveloperLayoutPane : View
{
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;
}

internal static class DeveloperColor
{
    public static readonly Dictionary<string, (double, double, double)> names = new Dictionary<string, (double, double, double)> { ["black"] = (0, 0, 0), ["white"] = (255, 255, 255), ["red"] = (255, 0, 0), ["green"] = (0, 128, 0), ["blue"] = (0, 0, 255), ["yellow"] = (255, 255, 0), ["orange"] = (255, 165, 0), ["purple"] = (128, 0, 128), ["gray"] = (128, 128, 128), ["grey"] = (128, 128, 128), ["silver"] = (192, 192, 192), ["maroon"] = (128, 0, 0), ["navy"] = (0, 0, 128), ["teal"] = (0, 128, 128), ["olive"] = (128, 128, 0), ["lime"] = (0, 255, 0), ["aqua"] = (0, 255, 255), ["cyan"] = (0, 255, 255), ["fuchsia"] = (255, 0, 255), ["magenta"] = (255, 0, 255), ["pink"] = (255, 192, 203), ["brown"] = (165, 42, 42), ["gold"] = (255, 215, 0), ["indigo"] = (75, 0, 130), ["rebeccapurple"] = (102, 51, 153), ["tomato"] = (255, 99, 71), ["coral"] = (255, 127, 80) };

    public static string hex(Color color)
    {
        return css(new NSColor(color), like: "#");
    }
}

internal record struct DeveloperColorSwatch(string value, DeveloperStyleContrast? contrast = null, Action<string>? onChange = null) : View
{
    public string value { get; init; } = value;
    private bool contrastShown = false;

    private bool apca = false;

    private Action<DeveloperCSSColor>? applyFix(string token)
    {
        if (!((onChange is { } __swiftOptional12)))
        {
            return null;
        }
        return (fix) => { __swiftOptional12(value.replacingOccurrences(of: token, with: DeveloperColor.css(DeveloperContrastFix.nsColor(fix), like: token))); contrastShown = false; };
    }
}

internal sealed class DeveloperColorPicking : NSObject
{
    private Action<NSColor>? handler;

    private DispatchWorkItem? pending;

    private NSColor? opened;
}

internal static class DeveloperComputedCategory
{
    private static readonly List<(string, List<string>)> lists = new List<(string, List<string>)> { ("Layout", new[] { "display", "margin", "padding", "height", "width", "position", "top", "right", "bottom", "left", "z-index", "float", "clear", "overflow", "resize", "clip", "visibility", "box-sizing", "align-content", "align-items", "align-self", "flex", "flex-basis", "flex-direction", "flex-flow", "flex-grow", "flex-shrink", "flex-wrap", "justify-content", "order", "inline-size", "block-size", "min-inline-size", "min-block-size", "max-inline-size", "max-block-size", "min-width", "max-width", "min-height", "max-height" }), ("Text", new[] { "font", "font-family", "font-size", "font-size-adjust", "font-stretch", "font-style", "font-variant", "font-weight", "font-smoothing", "direction", "tab-size", "text-align", "text-align-last", "text-decoration", "text-decoration-color", "text-decoration-line", "text-decoration-style", "text-indent", "text-justify", "text-overflow", "text-shadow", "text-transform", "text-size-adjust", "line-height", "vertical-align", "letter-spacing", "word-spacing", "white-space", "word-break", "word-wrap" }), ("Appearance", new[] { "color", "outline", "outline-color", "outline-offset", "outline-style", "Outline-width", "border", "border-image", "background", "cursor", "box-shadow", "≈", "tap-highlight-color" }), ("Animation", new[] { "animation", "animation-delay", "animation-direction", "animation-duration", "animation-fill-mode", "animation-iteration-count", "animation-name", "animation-play-state", "animation-timing-function", "transition", "transition-delay", "transition-duration", "transition-property", "transition-timing-function" }), ("Grid", new[] { "grid", "grid-column", "grid-row", "order", "place-items", "place-content", "place-self" }), ("Flex", new[] { "flex", "order", "place-items", "place-content", "place-self" }), ("Table", new[] { "border-collapse", "border-spacing", "caption-side", "empty-cells", "table-layout" }), ("Generated Content", new[] { "content", "quotes", "counter-reset", "counter-increment" }) };
}
