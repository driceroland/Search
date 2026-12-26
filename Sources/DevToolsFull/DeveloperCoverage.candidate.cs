// Generated from Sources/DevToolsFull/DeveloperCoverage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperCoverageMath
{
    public record struct Block(long start, long end, bool executed);

    public record struct Range(long start, long end, bool used)
    {
        public long length
        {
            get
            {
                return (end - start);
            }
        }
    }

    public enum Granularity
    {
        perFunction,
        perBlock,
    }

    public static class GranularityRawValues
    {
        public static string RawValue(Granularity value) => value switch
        {
            Granularity.perFunction => "Per function",
            Granularity.perBlock => "Per block",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public record struct Function(long start, long end);

    public record struct ExportEntry(string url, List<Span> ranges, string text)
    {
        public record struct Span(long start, long end);
    }

    public static long usedBytes(List<Range> ranges)
    {
        return ranges.reduce(0, (__swiftArg1_0, __swiftArg1_1) => (__swiftArg1_0 + ((__swiftArg1_1.used ? __swiftArg1_1.length : 0))));
    }

    public record struct CSSRule(Kind kind, long length, bool matched, bool media, string? name, List<string> references)
    {
        public enum Kind
        {
            style,
            keyframes,
            fontFace,
            other,
        }

        public static class KindRawValues
        {
            public static string RawValue(Kind value) => value switch
            {
                Kind.style => "style",
                Kind.keyframes => "keyframes",
                Kind.fontFace => "fontFace",
                Kind.other => "other",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }
    }

    public record struct Entry(string url, Kind kind, long total, long unused)
    {
        public enum Kind
        {
            javaScript,
            css,
        }

        public static class KindRawValues
        {
            public static string RawValue(Kind value) => value switch
            {
                Kind.javaScript => "JS",
                Kind.css => "CSS",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }

        public string id
        {
            get
            {
                return ((kind.rawValue + " ") + url);
            }
        }

        public long used
        {
            get
            {
                return (total - unused);
            }
        }

        public double usedFraction
        {
            get
            {
                return ((total > 0) ? (checked((double)(used)) / Double)(total) : 0);
            }
        }
    }

    public enum Filter
    {
        all,
        javaScript,
        css,
    }

    public static class FilterRawValues
    {
        public static string RawValue(Filter value) => value switch
        {
            Filter.all => "All",
            Filter.javaScript => "JavaScript",
            Filter.css => "CSS",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static string summary(List<Entry> entries)
    {
        var total = entries.reduce(0)((__swiftArg2_0, __swiftArg2_1) => (__swiftArg2_0 + __swiftArg2_1.total));
        var used = entries.reduce(0)((__swiftArg3_0, __swiftArg3_1) => (__swiftArg3_0 + __swiftArg3_1.used));
        return $"{(bytes(used))} of {(bytes(total))} used ({(percent(used: used, total: total))})";
    }

    public static string percent(long used, long total)
    {
        if (!((total > 0)))
        {
            return "0%";
        }
        var value = ((checked((double)(used)) / Double)(total) * 100);
        if (((value == 100) || (value == 0)))
        {
            return $"{(checked((long)(value)))}%";
        }
        return new String(format: "%.1f%%", value);
    }

    public static string bytes(long count)
    {
        return DeveloperFormat.bytes(count);
    }
}

internal sealed class DeveloperCoverage : ObservableObject
{
    public bool recording = false;

    public bool starting = false;

    public List<Entry> entries = new List<Entry> {  };

    public string? message;

    public long skippedSheets = 0;

    public Dictionary<string, Dictionary<long, bool>> lines = new Dictionary<string, Dictionary<long, bool>> {  };

    private record struct Script(string id, string url, string? target, long startLine, string? source, List<DeveloperCoverageMath.Block> blocks, List<DeveloperCoverageMath.Function>? functions, List<DeveloperCoverageMath.Range> ranges, Dictionary<long, bool> lines)
    {
        public string id { get; init; } = id;
        public string url { get; init; } = url;
        public string? target { get; init; } = target;
        public long startLine { get; init; } = startLine;
    }

    private Dictionary<string, Script> scripts = new Dictionary<string, Script> {  };

    private List<Entry> cssEntries = new List<Entry> {  };

    private Task<void, Never>? poll;

    private long generation = 0;

    public DeveloperCoverage(DeveloperToolsSession session)
    {
        this.session = session;
    }

    private Dictionary<string, Script>? lighthouseScripts;

    private bool lighthouseProfiler = false;

    public async Task<List<Entry>?> lighthouseStyleSheets()
    {
        if (!((session is { } __swiftOptional6) && __swiftOptional6.ready))
        {
            return null;
        }
        return await readStyleSheets(__swiftOptional6)?.entries;
    }

    public bool canExport
    {
        get
        {
            return scripts.values.contains((__swiftArg14_0) => (!__swiftArg14_0.ranges.isEmpty));
        }
    }

    public static readonly string styleSheetScript = "(() => {\n    const page = location.href.split(/[?#]/)[0];\n    const dynamic = /::?(?:hover|active|focus-visible|focus-within|focus|visited|target|before|after|first-line|first-letter|marker|placeholder|selection|backdrop|file-selector-button|cue|-webkit-[\\w-]+|-moz-[\\w-]+)(?:\\([^()]*\\))?/gi;\n    const cache = new Map;\n    const limit = 20000;\n    let count = 0;\n    let skipped = 0;\n    const sheets = [];\n    const seen = new Set;\n\n    function is(rule, name) {\n        return typeof globalThis[name] === \"function\" && rule instanceof globalThis[name];\n    }\n\n    function split(list) {\n        const parts = [];\n        let depth = 0, start = 0;\n        for (let i = 0; i < list.length; i++) {\n            const c = list[i];\n            if (c === \"(\" || c === \"[\") depth++;\n            else if (c === \")\" || c === \"]\") depth--;\n            else if (c === \",\" && depth === 0) { parts.push(list.slice(start, i)); start = i + 1; }\n        }\n        parts.push(list.slice(start));\n        return parts.map((part) => part.trim()).filter(Boolean);\n    }\n\n    function query(selector) {\n        if (cache.has(selector))\n            return cache.get(selector);\n        let found = false;\n        try {\n            found = !!document.querySelector(selector);\n        } catch {}\n        cache.set(selector, found);\n        return found;\n    }\n\n    function matches(selectorText) {\n        for (const part of split(selectorText || \"\")) {\n            let stripped = part.replace(dynamic, \"\").trim();\n            if (!stripped || /[>+~]$/.test(stripped))\n                stripped += \"*\";\n            if (query(stripped) || (stripped !== part && query(part)))\n                return true;\n        }\n        return false;\n    }\n\n    function media(text) {\n        if (!text)\n            return true;\n        try { return matchMedia(text).matches; } catch { return true; }\n    }\n\n    function names(value) {\n        return (value || \"\").split(\",\").map((name) => name.trim().replace(/^[\"']|[\"']$/g, \"\"))\n            .filter((name) => name && name !== \"none\" && name !== \"initial\" && name !== \"inherit\");\n    }\n\n    function walk(rules, applies, out) {\n        for (const rule of rules) {\n            if (count >= limit)\n                return;\n            if (is(rule, \"CSSStyleRule\")) {\n                count++;\n                const style = rule.style;\n                out.push({kind: \"style\", length: rule.cssText.length, matched: matches(rule.selectorText),\n                          media: applies, refs: names(style.animationName).concat(names(style.fontFamily))});\n            } else if (is(rule, \"CSSImportRule\")) {\n                visit(rule.styleSheet, applies && media(rule.media?.mediaText));\n            } else if (is(rule, \"CSSMediaRule\")) {\n                walk(rule.cssRules, applies && media(rule.media?.mediaText), out);\n            } else if (is(rule, \"CSSSupportsRule\")) {\n                let supported = true;\n                try { supported = CSS.supports(rule.conditionText); } catch {}\n                walk(rule.cssRules, applies && supported, out);\n            } else if (is(rule, \"CSSKeyframesRule\")) {\n                count++;\n                out.push({kind: \"keyframes\", length: rule.cssText.length, media: applies, name: rule.name});\n            } else if (is(rule, \"CSSFontFaceRule\")) {\n                count++;\n                out.push({kind: \"fontFace\", length: rule.cssText.length, media: applies,\n                          name: names(rule.style.getPropertyValue(\"font-family\"))[0] ?? \"\"});\n            } else if (rule.cssRules) {\n                // @layer, @container, @scope: their rules, as they are.\n                walk(rule.cssRules, applies, out);\n            } else {\n                count++;\n                out.push({kind: \"other\", length: rule.cssText.length, media: applies});\n            }\n        }\n    }\n\n    function visit(sheet, applies) {\n        if (!sheet || seen.has(sheet))\n            return;\n        seen.add(sheet);\n        let rules;\n        try { rules = sheet.cssRules; } catch { skipped++; return; }\n        if (!rules) { skipped++; return; }\n        const out = [];\n        walk(rules, applies && !sheet.disabled && media(sheet.media?.mediaText), out);\n        sheets.push({url: sheet.href ? sheet.href.split(/[?#]/)[0] : page, rules: out});\n    }\n\n    try {\n        for (const sheet of document.styleSheets)\n            visit(sheet, true);\n        for (const sheet of document.adoptedStyleSheets ?? [])\n            visit(sheet, true);\n    } catch {}\n    return {sheets, skipped};\n})()";
}
