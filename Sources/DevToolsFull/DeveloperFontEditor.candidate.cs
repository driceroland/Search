// Generated from Sources/DevToolsFull/DeveloperFontEditor.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperFontEditor
{
    public record struct Metric(string name, string title, List<string> units, Dictionary<string, ClosedRange<double>> ranges, double step)
    {
        public string name { get; init; } = name;
        public string title { get; init; } = title;
        public List<string> units { get; init; } = units;
        public Dictionary<string, ClosedRange<double>> ranges { get; init; } = ranges;
        public double step { get; init; } = step;
    }

    public static bool carriesButton(List<DeveloperToolsSession.Detail> properties, long at)
    {
        return (properties.firstIndex((__swiftArg1_0) => (__swiftArg1_0.enabled && Self.properties.contains(__swiftArg1_0.name))) == at);
    }

    public static string css(double number, string unit, double step)
    {
        var rounded = ((step >= 1) ? (((number / step)).rounded() * step) : (((number * 100)).rounded() / 100));
        return (DeveloperColorFormats.number(rounded) + unit);
    }

    public static List<string> families(string value)
    {
        return developerSplitLayers(value).map((__swiftArg3_0) => __swiftArg3_0.trimmingCharacters(@in: new CharacterSet(charactersIn: " \"'"))).filter((__swiftArg4_0) => (!__swiftArg4_0.isEmpty));
    }

    public static string familyCSS(List<string> families)
    {
        return families.filter((__swiftArg5_0) => (!__swiftArg5_0.isEmpty)).map((name) => ((generic.contains(name) || (!name.contains)(" ")) ? name : $"\"{(name)}\"")).joined(separator: ", ");
    }
}

internal record struct DeveloperFontEditorButton(DeveloperToolsSession.StyleRule rule, Action<string, string?> onSet) : View
{
    public DeveloperToolsSession.StyleRule rule { get; init; } = rule;
    public Action<string, string?> onSet { get; init; } = onSet;
    private bool shown = false;
}

internal record struct DeveloperFontEditorView(DeveloperToolsSession.StyleRule rule, Action<string, string?> onSet) : View
{
    public DeveloperToolsSession.StyleRule rule { get; init; } = rule;
    public Action<string, string?> onSet { get; init; } = onSet;
    private List<string> families = new List<string> {  };

    private Dictionary<string, string> values = new Dictionary<string, string> {  };

    private static readonly List<string> installed = NSFontManager.shared.availableFontFamilies.sorted();

    private View pick(string name, long at)
    {
        return new Button(name, () => { families[at] = name; commitFamilies(); });
    }

    private string? current(string name)
    {
        return rule.properties.last((__swiftArg7_0) => ((__swiftArg7_0.name == name) && __swiftArg7_0.enabled))?.value;
    }

    private void load()
    {
        families = DeveloperFontEditor.families((current("font-family") ?? ""));
        if (families.isEmpty)
        {
            families = new[] { "" };
        }
        foreach (var metric in DeveloperFontEditor.metrics)
        {
            values[metric.name] = (current(metric.name) ?? "");
        }
    }

    private void commitFamilies()
    {
        var css = DeveloperFontEditor.familyCSS(families);
        onSet("font-family", (css.isEmpty ? null : css));
    }
}
