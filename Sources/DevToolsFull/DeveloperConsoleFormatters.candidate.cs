// Generated from Sources/DevToolsFull/DeveloperConsoleFormatters.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class ConsoleJsonMLStyle
{
    public static readonly HashSet<string> allowedProperties = new[] { "color", "background", "background-color", "font", "font-weight", "font-style", "font-size", "font-family", "font-variant", "text-decoration", "text-decoration-line", "text-decoration-color", "text-transform", "text-align", "text-indent", "text-shadow", "letter-spacing", "word-spacing", "line-height", "white-space", "vertical-align", "display", "opacity", "border-radius", "box-shadow", "outline", "width", "height", "min-width", "min-height", "max-width", "max-height" };

    private static double pixels(string? value)
    {
        if (!((value is { } __swiftOptional3)))
        {
            return 0;
        }
        if (__swiftOptional3.hasSuffix("px"))
        {
            return (checked((double)(__swiftOptional3.dropLast(2))) ?? 0);
        }
        if (__swiftOptional3.hasSuffix("em"))
        {
            return (((checked((double)(__swiftOptional3.dropLast(2))) ?? 0)) * 11);
        }
        return (checked((double)(__swiftOptional3)) ?? 0);
    }
}

internal static class ConsoleJsonMLLayout
{
    public record struct Line(double indent, List<Run> runs);

    public static readonly HashSet<string> blockTags = new[] { "div", "li", "tr", "ol", "table" };
}

internal record struct ConsoleCustomPreview(ConsoleRemoteObject @object, ConsoleRemoteObject? config, long formatter, ConsoleJsonML header, bool hasBody, Dictionary<long, ConsoleRemoteObject> objects)
{
    public ConsoleRemoteObject @object { get; init; } = @object;
    public ConsoleRemoteObject? config { get; init; } = config;
    public long formatter { get; init; } = formatter;
    public ConsoleJsonML header { get; init; } = header;
    public bool hasBody { get; init; } = hasBody;
    public Dictionary<long, ConsoleRemoteObject> objects { get; init; } = objects;
}

internal record struct ConsoleCustomBody(ConsoleJsonML body, Dictionary<long, ConsoleRemoteObject> objects)
{
    public ConsoleJsonML body { get; init; } = body;
    public Dictionary<long, ConsoleRemoteObject> objects { get; init; } = objects;
}

internal static class ConsoleCustomFormatting
{
    public static string key(ConsoleRemoteObject @object, ConsoleRemoteObject? config)
    {
        return ((((@object.objectId ?? "")) + "|") + ((config.map((__swiftArg6_0) => (__swiftArg6_0.objectId ?? (((__swiftArg6_0.type + ":") + ((__swiftArg6_0.value?.@string ?? "")))))) ?? "")));
    }

    public static readonly string function = "function(mode, formatterIndex, formatterConfig) {\n    const formatters = window.devtoolsFormatters;\n    if (!Array.isArray(formatters)) return null;\n    const reply = {};\n    let count = 0;\n    const encode = (node, depth) => {\n        if (depth > 64) throw new Error(\"JsonML is too deep\");\n        if (typeof node === \"string\") return node;\n        if (typeof node === \"number\" || typeof node === \"boolean\") return String(node);\n        if (!Array.isArray(node) || typeof node[0] !== \"string\") throw new Error(\"Not JsonML\");\n        const tag = node[0];\n        const attributed = node.length > 1 && node[1] !== null && typeof node[1] === \"object\" && !Array.isArray(node[1]);\n        const attributes = attributed ? node[1] : {};\n        if (tag === \"object\") {\n            const ref = count++;\n            reply[\"o\" + ref] = attributes.object;\n            let configRef = null;\n            if (\"config\" in attributes) {\n                configRef = count++;\n                reply[\"o\" + configRef] = attributes.config;\n            }\n            return [\"object\", {ref: ref, config: configRef}];\n        }\n        const style = typeof attributes.style === \"string\" ? attributes.style : \"\";\n        return [tag, {style: style}].concat(node.slice(attributed ? 2 : 1).map((child) => encode(child, depth + 1)));\n    };\n    const wantsBody = mode === \"body\";\n    const start = wantsBody ? formatterIndex : 0;\n    const end = wantsBody ? formatterIndex + 1 : formatters.length;\n    for (let position = start; position < end; position++) {\n        const formatter = formatters[position];\n        try {\n            if (!formatter) continue;\n            const method = wantsBody ? formatter.body : formatter.header;\n            if (typeof method !== \"function\") continue;\n            const markup = method.call(formatter, this, formatterConfig);\n            if (markup === null || markup === undefined) continue;\n            let more = false;\n            if (!wantsBody && typeof formatter.hasBody === \"function\") {\n                try { more = !!formatter.hasBody.call(formatter, this, formatterConfig); } catch (error) {}\n            }\n            reply.json = JSON.stringify(encode(markup, 0));\n            reply.hasBody = more;\n            reply.formatter = position;\n            return reply;\n        } catch (error) {\n            count = 0;\n        }\n    }\n    return null;\n}";

    public record struct Reply(string json, bool hasBody, long formatter, Dictionary<long, ConsoleRemoteObject> objects)
    {
        public string json { get; init; } = json;
        public bool hasBody { get; init; } = hasBody;
        public long formatter { get; init; } = formatter;
        public Dictionary<long, ConsoleRemoteObject> objects { get; init; } = objects;
    }
}
