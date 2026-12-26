// Generated from Sources/DevToolsFull/DeveloperSourcesPreferences.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperSourcesPreferences
{
    public static readonly string codeFoldingKey = "DeveloperSourcesCodeFolding";

    public static readonly string inlineValuesKey = "DeveloperSourcesInlineValues";

    public static readonly string detectIndentationKey = "DeveloperSourcesDetectIndentation";

    public static readonly string defaultIndentationKey = "DeveloperSourcesDefaultIndentation";

    public static readonly string tabMovesFocusKey = "DeveloperSourcesTabMovesFocus";

    public static readonly string autoRevealKey = "DeveloperSourcesAutoReveal";

    public static readonly string searchContentScriptsKey = "DeveloperSourcesSearchContentScripts";

    public static readonly string scrollPastEndKey = "DeveloperSourcesScrollPastEnd";

    public record struct IndentationChoice(string title, string value)
    {
        public string title { get; init; } = title;
        public string value { get; init; } = value;
        public string id
        {
            get
            {
                return value;
            }
        }
    }

    public static readonly string defaultIndentation = "    ";

    public static string indentUnit(string @for, UserDefaults @in = DevDefaults.store)
    {
        var saved = @in.@string(forKey: defaultIndentationKey);
        var fallback = (saved.flatMap((value) => (indentationChoices.contains((__swiftArg1_0) => (__swiftArg1_0.value == value)) ? value : null)) ?? defaultIndentation);
        return SourceIndentation.unit(@for: @for, detect: @bool(detectIndentationKey, @default: true, @in: @in), fallback: fallback);
    }
}

internal static class SourceIndentation
{
    public static string insertion(string unit, long column)
    {
        if (!((unit != "\t") && (!unit.isEmpty)))
        {
            return "\t";
        }
        var width = unit.count;
        return new String(repeating: " ", count: ((width - max)(0, column) % width));
    }
}
