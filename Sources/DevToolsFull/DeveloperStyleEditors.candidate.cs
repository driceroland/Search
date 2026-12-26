// Generated from Sources/DevToolsFull/DeveloperStyleEditors.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperColorFormats
{
    public record struct Option(string text, long section)
    {
        public string text { get; init; } = text;
        public long section { get; init; } = section;
    }

    public static string number(double value)
    {
        var text = new String(format: "%.2f", value);
        while (text.contains(".") && text.hasSuffix("0"))
        {
            text.removeLast();
        }
        if (text.hasSuffix("."))
        {
            text.removeLast();
        }
        return ((text == "-0") ? "0" : text);
    }

    private static double linearize(double c)
    {
        return ((Math.Abs(c) <= 0.04045) ? (c / 12.92) : ((((c < 0) ? (-1) : 1)) * pow)((((Math.Abs(c) + 0.055)) / 1.055), 2.4));
    }

    private static double gamma(double c)
    {
        return ((Math.Abs(c) <= 0.0031308) ? (c * 12.92) : ((((c < 0) ? (-1) : 1)) * (((1.055 * pow)(Math.Abs(c), (1 / 2.4)) - 0.055))));
    }

    private static readonly List<List<double>> srgbToXYZ = new List<List<double>> { new[] { 0.41239079926595934, 0.357584339383878, 0.1804807884018343 }, new[] { 0.21263900587151027, 0.715168678767756, 0.07219231536073371 }, new[] { 0.01933081871559182, 0.11919477979462598, 0.9505321522496607 } };

    private static (double, double, double) cieLab(List<double> linear)
    {
        var d65 = multiply(srgbToXYZ, linear);
        var d50 = multiply(new[] { new[] { 1.0479298208405488, 0.022946793341019088, (-0.05019222954313557) }, new[] { 0.029627815688159344, 0.990434484573249, (-0.01707382502938514) }, new[] { (-0.009243058152591178), 0.015055144896577895, 0.7518742899580008 } }, d65);
        var white = new[] { (0.3457 / 0.3585), 1, ((((1 - 0.3457) - 0.3585)) / 0.3585) };
        var f = zip(d50, white).map((value, w) => { var t = (value / w); return ((t > (216.0 / 24389)) ? cbrt(t) : (((((24389.0 / 27) * t) + 16)) / 116)); });
        return (((116 * f)[1] - 16), (500 * ((f[0] - f)[1])), (200 * ((f[1] - f)[2])));
    }

    private static (double, double, double) okLab(List<double> linear)
    {
        var lms = multiply(new[] { new[] { 0.4122214708, 0.5363325363, 0.0514459929 }, new[] { 0.2119034982, 0.6806995451, 0.1073969566 }, new[] { 0.0883024619, 0.2817188376, 0.6299787005 } }, linear).map(cbrt);
        var lab = multiply(new[] { new[] { 0.2104542553, 0.7936177850, (-0.0040720468) }, new[] { 1.9779984951, (-2.4285922050), 0.4505937099 }, new[] { 0.0259040371, 0.7827717662, (-0.8086757660) } }, lms);
        return (lab[0], lab[1], lab[2]);
    }

    private static List<double> displayP3(List<double> linear)
    {
        return multiply(new[] { new[] { 2.493496911941425, (-0.9313836179191239), (-0.40271078445071684) }, new[] { (-0.8294889695615747), 1.7626640603183463, 0.023624685841943577 }, new[] { 0.03584583024378447, (-0.07617238926804182), 0.9568845240076872 } }, multiply(srgbToXYZ, linear)).map(gamma);
    }
}

internal static class DeveloperEasing
{
    public static readonly List<List<(string name, string value)>> presets = new List<List<(string name, string value)>> { new[] { ("linear", "linear") }, new[] { ("ease-in-out", "ease-in-out"), ("In Out · Sine", "cubic-bezier(0.45, 0.05, 0.55, 0.95)"), ("In Out · Quadratic", "cubic-bezier(0.46, 0.03, 0.52, 0.96)"), ("In Out · Cubic", "cubic-bezier(0.65, 0.05, 0.36, 1)"), ("Fast Out, Slow In", "cubic-bezier(0.4, 0, 0.2, 1)"), ("In Out · Back", "cubic-bezier(0.68, -0.55, 0.27, 1.55)") }, new[] { ("Fast Out, Linear In", "cubic-bezier(0.4, 0, 1, 1)"), ("ease-in", "ease-in"), ("In · Sine", "cubic-bezier(0.47, 0, 0.75, 0.72)"), ("In · Quadratic", "cubic-bezier(0.55, 0.09, 0.68, 0.53)"), ("In · Cubic", "cubic-bezier(0.55, 0.06, 0.68, 0.19)"), ("In · Back", "cubic-bezier(0.6, -0.28, 0.74, 0.05)") }, new[] { ("ease-out", "ease-out"), ("Out · Sine", "cubic-bezier(0.39, 0.58, 0.57, 1)"), ("Out · Quadratic", "cubic-bezier(0.25, 0.46, 0.45, 0.94)"), ("Out · Cubic", "cubic-bezier(0.22, 0.61, 0.36, 1)"), ("Linear Out, Slow In", "cubic-bezier(0, 0, 0.2, 1)"), ("Out · Back", "cubic-bezier(0.18, 0.89, 0.32, 1.28)") } };

    public static readonly Dictionary<string, List<double>> keywords = new Dictionary<string, List<double>> { ["linear"] = new[] { 0, 0, 1, 1 }, ["ease"] = new[] { 0.25, 0.1, 0.25, 1 }, ["ease-in"] = new[] { 0.42, 0, 1, 1 }, ["ease-out"] = new[] { 0, 0, 0.58, 1 }, ["ease-in-out"] = new[] { 0.42, 0, 0.58, 1 } };

    public static bool isTimingProperty(string name)
    {
        return new[] { "transition", "transition-timing-function", "animation", "animation-timing-function" }.contains(name);
    }
}

internal record struct DeveloperEasingSwatch(string value, Action<string>? onChange) : View
{
    public string value { get; init; } = value;
    public Action<string>? onChange { get; init; } = onChange;
    private bool shown = false;
}

internal record struct DeveloperBezierCurve(List<double> points) : Shape
{
    public List<double> points { get; init; } = points;
}

internal record struct DeveloperBezierEditor(Action<string> onChange) : View
{
    public Action<string> onChange { get; init; } = onChange;
    public List<double> points;

    private void set(List<double> @new, string? text)
    {
        points = @new.map((__swiftArg5_0) => (((__swiftArg5_0 * 100)).rounded() / 100));
        onChange((text ?? DeveloperEasing.css(points)));
    }
}

internal record struct DeveloperShadow
{
    public bool inset = false;

    public string color = "";

    public bool hasSpread = false;
}

internal record struct DeveloperShadowSwatch(string property, string value, Action<string>? onChange) : View
{
    public string property { get; init; } = property;
    public string value { get; init; } = value;
    public Action<string>? onChange { get; init; } = onChange;
    private bool shown = false;
}

internal record struct DeveloperShadowEditor(bool spread, Action<string> onChange) : View
{
    public bool spread { get; init; } = spread;
    public Action<string> onChange { get; init; } = onChange;
    public DeveloperShadow shadow;

    private void commit()
    {
        onChange(shadow.css(spread: spread));
    }
}

internal static class DeveloperLayoutEditor
{
    public static readonly List<(string, List<string>)> flexbox = new List<(string, List<string>)> { ("flex-direction", new[] { "row", "column", "row-reverse", "column-reverse" }), ("flex-wrap", new[] { "nowrap", "wrap", "wrap-reverse" }), ("align-content", new[] { "center", "flex-start", "flex-end", "space-around", "space-between", "stretch" }), ("justify-content", new[] { "center", "flex-start", "flex-end", "space-between", "space-around", "space-evenly" }), ("align-items", new[] { "center", "flex-start", "flex-end", "stretch", "baseline" }) };

    public static readonly List<(string, List<string>)> grid = new List<(string, List<string>)> { ("grid-auto-flow", new[] { "row", "column" }), ("align-content", new[] { "center", "start", "end", "space-between", "space-around", "space-evenly", "stretch" }), ("justify-content", new[] { "center", "start", "end", "space-between", "space-around", "space-evenly", "stretch" }), ("align-items", new[] { "center", "start", "end", "stretch", "baseline" }), ("justify-items", new[] { "center", "start", "end", "stretch" }) };

    public static (string? direction, bool dense) autoFlow(string? value)
    {
        var words = ((value ?? "")).split(separator: " ").map(String.init);
        return (words.first((__swiftArg8_0) => (__swiftArg8_0 != "dense")), words.contains("dense"));
    }

    public static string? autoFlow(string? direction, bool dense)
    {
        var words = new[] { direction, (dense ? "dense" : null) }.compactMap((__swiftArg9_0) => __swiftArg9_0);
        return (words.isEmpty ? null : words.joined(separator: " "));
    }
}

internal record struct DeveloperLayoutEditorButton(string kind, DeveloperToolsSession.StyleRule rule, Action<string, string?> onSet) : View
{
    public string kind { get; init; } = kind;
    public DeveloperToolsSession.StyleRule rule { get; init; } = rule;
    public Action<string, string?> onSet { get; init; } = onSet;
    private bool shown = false;
}

internal struct DeveloperDOMBreakpointsPane : View
{
    public DeveloperToolsSession session;

    public DeveloperDebugger debugger;
}

internal record struct DeveloperPropertiesPane(long node) : View
{
    public long node { get; init; } = node;
    public DeveloperToolsSession session;

    private bool showAll = false;

    private string filter = "";

    private List<DeveloperToolsSession.PropertyItem> items = new List<DeveloperToolsSession.PropertyItem> {  };
}

internal record struct DeveloperPropertyRow(long node, DeveloperToolsSession.PropertyItem item, bool showAll) : View
{
    public long node { get; init; } = node;
    public DeveloperToolsSession.PropertyItem item { get; init; } = item;
    public bool showAll { get; init; } = showAll;
    public DeveloperToolsSession session;

    private bool open = false;

    private List<DeveloperToolsSession.PropertyItem>? children;
}

internal record struct DeveloperAccessibilityPane(long node) : View
{
    public long node { get; init; } = node;
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;

    private DeveloperToolsSession.AccessibilityDetails? details;

    private double indentation(long depth)
    {
        return ((8 + CGFloat)(Math.Min(depth, 8)) * 8);
    }
}
