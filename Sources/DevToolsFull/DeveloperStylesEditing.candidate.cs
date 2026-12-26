// Generated from Sources/DevToolsFull/DeveloperStylesEditing.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperStyleRuleView(DeveloperToolsSession.StyleRule rule, List<long> shown, DeveloperStyleContrast? contrast = null) : View
{
    public DeveloperToolsSession.StyleRule rule { get; init; } = rule;
    public List<long> shown { get; init; } = shown;
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;

    private ValueTip? tip;

    private Dictionary<string, string> mathTips = new Dictionary<string, string> {  };

    private record struct ValueTip(DeveloperStyleEditing.Field field, List<string> lines)
    {
        public DeveloperStyleEditing.Field field { get; init; } = field;
        public List<string> lines { get; init; } = lines;
    }

    private List<Detail> current
    {
        get
        {
            return (session.matchedStyles.first((__swiftArg1_0) => ((__swiftArg1_0.id == rule.id) && (__swiftArg1_0.style == rule.style)))?.properties ?? rule.properties);
        }
    }

    private string selectorHelp
    {
        get
        {
            if (!((!rule.inline) && (rule.origin != "inline") && (!rule.atRule) && (!rule.selector.hasPrefix)("@")))
            {
                return (rule.selectorEditable ? "Click to edit the selector" : "");
            }
            return DeveloperStyleSpecificity.tooltip(@for: rule.selector);
        }
    }

    private void hoverSelector(bool inside)
    {
        if (rule.atRule)
        {
            return;
        }
        if ((rule.selector == "element.style"))
        {
            session.highlightNode((inside ? ((rule.inherited ? rule.sectionNode : session.selectedNode)) : null));
        }
        else
        {
            session.highlightSelector((inside ? rule.selector : null));
        }
    }

    private View ruleMenu
    {
        get
        {
            new Button("Copy selector", () => copy(rule.selector));
            new Button("Copy rule", () => copy(DeveloperStyleEditing.ruleText(selector: rule.selector, properties: current)));
            new Button("Copy all declarations", () => copy(DeveloperStyleEditing.allDeclarations(current)));
            new Button("Copy all CSS changes", () => copy(elements.changesText));
        }
    }

    private List<string> variableChain(string reference)
    {
        return session.variableChain(reference);
    }

    private string mathKey(Detail property)
    {
        return $"{(session.domRevision)} {((session.selectedNode ?? 0))} {(property.name)}: {(property.value)}";
    }

    private View declarationMenu(Detail property)
    {
        new Button("Copy declaration", () => copy(DeveloperStyleEditing.declarationText(property)));
        new Button("Copy property", () => copy(property.name));
        new Button("Copy value", () => copy((property.value + ((property.important ? " !important" : "")))));
        new Button("Copy rule", () => copy(DeveloperStyleEditing.ruleText(selector: rule.selector, properties: current)));
        new Button("Copy declaration as JS", () => copy(DeveloperStyleEditing.javaScript(property)));
        new Divider();
        new Button("Copy all declarations", () => copy(DeveloperStyleEditing.allDeclarations(current)));
        new Button("Copy all declarations as JS", () => copy(DeveloperStyleEditing.allJavaScript(current)));
        new Button("Copy all CSS changes", () => copy(elements.changesText));
        new Divider();
        new Button("View computed value", () => session.showComputed(property.name));
    }

    private void copy(string text)
    {
        DeveloperToolsSession.copyToPasteboard(text);
    }

    private void setValue(string value, long at)
    {
        update(at: at, (__swiftArg24_0) => { __swiftArg24_0.value = value; });
    }

    private string? highlighted(List<string> items, DeveloperElementsState.StyleEdit edit)
    {
        return (items.isEmpty ? null : items[Math.Min(Math.Max(edit.highlight, 0), (items.count - 1))]);
    }
}

internal record struct DeveloperStyleField(NSTextAlignment alignment, Func<Key, string, NSRange, Reply> onKey, Action onEnd) : NSViewRepresentable
{
    public Func<Key, string, NSRange, Reply> onKey { get; init; } = onKey;
    public Action onEnd { get; init; } = onEnd;
    public string text;

    public Coordinator makeCoordinator()
    {
        return new Coordinator(this);
    }

    public sealed class Field : NSTextField
    {
        private bool removing = false;
    }

    public sealed class Coordinator : NSObject, NSTextFieldDelegate
    {
        public DeveloperStyleField parent;

        public Coordinator(DeveloperStyleField parent)
        {
            this.parent = parent;
        }
    }
}

internal static class DeveloperStyleEditing
{
    public record struct Step(string text, NSRange range)
    {
        public string text { get; init; } = text;
        public NSRange range { get; init; } = range;
    }

    public static string functionHelp(string name)
    {
        Dictionary<string, string> help = new Dictionary<string, string> { ["calc"] = "Works out the value from an expression", ["min"] = "The smallest of the values", ["max"] = "The largest of the values", ["clamp"] = "The middle value, kept between the smallest and the largest", ["var"] = "The value of a custom property", ["env"] = "The value of an environment variable", ["attr"] = "The value of the element's attribute", ["url"] = "A file the value refers to", ["rgb"] = "A colour from red, green and blue", ["rgba"] = "A colour from red, green, blue and alpha", ["hsl"] = "A colour from hue, saturation and lightness", ["hsla"] = "A colour from hue, saturation, lightness and alpha", ["hwb"] = "A colour from hue, whiteness and blackness", ["lab"] = "A colour in CIE Lab", ["lch"] = "A colour in CIE LCH", ["oklab"] = "A colour in Oklab", ["oklch"] = "A colour in OkLCH", ["color"] = "A colour in a named colour space", ["color-mix"] = "Two colours mixed", ["linear-gradient"] = "A gradient along a line", ["radial-gradient"] = "A gradient out from a point", ["conic-gradient"] = "A gradient around a point", ["repeating-linear-gradient"] = "A repeating gradient along a line", ["repeating-radial-gradient"] = "A repeating gradient out from a point", ["cubic-bezier"] = "An easing curve from two control points", ["steps"] = "An easing in equal steps", ["linear"] = "An easing through the points given", ["translate"] = "Moves the element", ["translatex"] = "Moves the element across", ["translatey"] = "Moves the element up or down", ["translate3d"] = "Moves the element in 3D", ["rotate"] = "Turns the element", ["scale"] = "Resizes the element", ["skew"] = "Slants the element", ["matrix"] = "A 2D transform matrix", ["matrix3d"] = "A 3D transform matrix", ["repeat"] = "Repeats grid tracks", ["minmax"] = "A grid track between two sizes", ["fit-content"] = "A size that fits the content, up to a limit", ["blur"] = "Blurs the element", ["brightness"] = "Brightens or darkens the element", ["drop-shadow"] = "A shadow following the element's shape" };
        return ($"{(name)}() — " + ((help[name] ?? "a CSS function")));
    }

    public static string lastWord(string value)
    {
        return (value.split(separator: " ", omittingEmptySubsequences: false).last.map(String.init) ?? "");
    }

    public static string completeValue(string value, string with)
    {
        var words = value.split(separator: " ", omittingEmptySubsequences: false).map(String.init);
        if (words.isEmpty)
        {
            words = new[] { "" };
        }
        words[(words.count - 1)] = with;
        return words.joined(separator: " ");
    }

    public record struct Segment(string text, string? variable)
    {
        public string text { get; init; } = text;
        public string? variable { get; init; } = variable;
    }

    public static List<Segment> flowPieces(string value)
    {
        return segments(value).flatMap((segment) => { if (!((segment.variable == null))) {     return new[] { segment }; } List<Segment> pieces = new List<Segment> {  }; string word = ""; foreach (var character in segment.text) {     word.append(character);     if ((character == " "))     {         pieces.append(new Segment(text: word, variable: null));         word = "";     } } if ((!word.isEmpty)) {     pieces.append(new Segment(text: word, variable: null)); } return pieces; });
    }

    public static string declarationText(Detail property)
    {
        return $"{(property.name)}: {(property.value)}{((property.important ? " !important" : ""))};";
    }

    public static string javaScript(Detail property)
    {
        string name = "";
        if (property.name.hasPrefix("--"))
        {
            name = $"'{(property.name)}'";
        }
        else
        {
            bool upper = false;
            foreach (var character in property.name)
            {
                if ((character == "-"))
                {
                    upper = true;
                    continue;
                }
                if (upper && character.isLetter)
                {
                    name += character.uppercased();
                }
                else
                {
                    if (upper)
                    {
                        name += "-";
                    }
                    name.append(character);
                }
                upper = false;
            }
            if (upper)
            {
                name += "-";
            }
        }
        var value = ((property.value + ((property.important ? " !important" : "")))).replacingOccurrences(of: "'", with: "\\'");
        return $"{(name)}: '{(value)}'";
    }

    public static string ruleText(string selector, List<Detail> properties)
    {
        return (((selector + " {\n") + properties.map)((__swiftArg44_0) => (("  " + __swiftArg44_0.text) + "\n")).joined() + "}");
    }
}

internal struct DeveloperEventListenersView : View
{
    public DeveloperToolsSession session;

    private DeveloperElementsState elements;

    private Dictionary<long, string> sources = new Dictionary<long, string> {  };

    public DeveloperEventListenersView(DeveloperToolsSession session)
    {
        _session = new ObservedObject(wrappedValue: session);
        _elements = new ObservedObject(wrappedValue: session.elements);
    }

    private string category = "All";
}
