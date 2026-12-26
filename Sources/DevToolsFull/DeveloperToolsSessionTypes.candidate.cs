// Generated from Sources/DevToolsFull/DeveloperToolsSessionTypes.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

partial class DeveloperToolsSession
{
    public record struct DOMNode(long id, long? parent, long type, string name, string text, List<string> attributes, List<long> children, long count, string? pseudoType, string? shadowRootType, List<string> flags)
    {
        public long id { get; init; } = id;
        public long? parent { get; init; } = parent;
        public long type { get; init; } = type;
        public string name { get; init; } = name;
        public static readonly long inlineTextLimit = 80;

        public bool isExtraChild
        {
            get
            {
                return (childRank != 5);
            }
        }

        public static long extraCount(List<long> ids, Dictionary<long, DOMNode> @in)
        {
            return ids.filter((__swiftArg4_0) => (@in[__swiftArg4_0].map((__swiftArg5_0) => (__swiftArg5_0.isExtraChild && (__swiftArg5_0.type != 9))) ?? false)).count;
        }
    }

    public record struct Detail(string name, string value, bool enabled, bool important, bool parsed, bool overridden, bool inheritable, List<Detail> longhands)
    {
        public string id
        {
            get
            {
                return name;
            }
        }

        public string text
        {
            get
            {
                string line = $"{(name)}: {(value)}{((important ? " !important" : ""))};";
                return (enabled ? line : $"");
            }
        }
    }

    public record struct StyleID(string sheet, long ordinal)
    {
        public string sheet { get; init; } = sheet;
        public long ordinal { get; init; } = ordinal;
    }

    public record struct StyleRule(long id, string selector, string origin, List<Detail> properties, StyleID? style, StyleID? rule, string? section, long? sectionNode, bool inherited, string? pseudo, List<string> groupings, string? sourceURL, long? sourceLine, long? sourceColumn)
    {
        public long id { get; init; } = id;
        public string selector { get; init; } = selector;
        public string origin { get; init; } = origin;
        public bool editable
        {
            get
            {
                return (style != null);
            }
        }

        public bool inline
        {
            get
            {
                return (id == 0);
            }
        }
    }

    public record struct EventListener
    {
        public readonly long id;

        public readonly string type;

        public readonly string target;

        public readonly string handler;

        public readonly string? framework;

        public readonly bool useCapture;

        public readonly bool passive;

        public readonly bool once;

        public readonly bool isAttribute;

        public bool disabled;

        public readonly string url;

        public readonly long? line;

        public readonly long? column;

        public string location
        {
            get
            {
                if (!((!url.isEmpty)))
                {
                    return (line.map((__swiftArg6_0) => $"line {((__swiftArg6_0 + 1))}") ?? "");
                }
                var name = (new URL(@string: url)?.lastPathComponent ?? url);
                return (name + ((line.map((__swiftArg7_0) => $":{((__swiftArg7_0 + 1))}") ?? "")));
            }
        }
    }

    public record struct ConsoleLine(string level, string text, string? url = null, long? line = null, long repeatCount = 1, ConsoleMessageDetails? details = null)
    {
        public string level { get; init; } = level;
        public string text { get; init; } = text;
    }

    public record struct Request(string id, string url, string method, string type, string? loader, double? started = null, double? sent = null, double? received = null, double? ended = null, long? status = null, string? statusText = null, string? mimeType = null, long? bytes = null, string? initiatorURL = null, string? initiatorType = null, double? wallStarted = null, string? documentURL = null, string? referrerPolicy = null, long? number = null, string? frameId = null, string? originalURL = null, string? failure = null, bool cached = false)
    {
        public string id { get; init; } = id;
        public string url { get; init; } = url;
        public string method { get; init; } = method;
        public string? loader { get; init; } = loader;
        public bool failed
        {
            get
            {
                return ((failure != null) || (((status ?? 0)) >= 400));
            }
        }
    }

    public record struct ResourceFrame(string id, string? parent, string url, string name)
    {
        public string id { get; init; } = id;
        public string? parent { get; init; } = parent;
        public string url { get; init; } = url;
        public string name { get; init; } = name;
    }

    public record struct Resource(string frame, string url, string type)
    {
        public string frame { get; init; } = frame;
        public string url { get; init; } = url;
        public string type { get; init; } = type;
        public string id
        {
            get
            {
                return ((frame + "\n") + url);
            }
        }
    }

    public record struct Timing(string type, double start, double end, long depth, Dictionary<string, string> data, List<string> stack, List<ConsoleCallFrame> frames)
    {
        public string type { get; init; } = type;
        public double end { get; init; } = end;
        public double milliseconds
        {
            get
            {
                return (((end - start)) * 1_000);
            }
        }
    }

    public enum NetworkCondition
    {
        unrestricted,
        fast4G,
        slow4G,
        threeG,
        offline,
    }

    public static class NetworkConditionRawValues
    {
        public static string RawValue(NetworkCondition value) => value switch
        {
            NetworkCondition.unrestricted => "No throttling",
            NetworkCondition.fast4G => "Fast 4G",
            NetworkCondition.slow4G => "Slow 4G",
            NetworkCondition.threeG => "3G",
            NetworkCondition.offline => "Offline",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }
}

internal record struct DeveloperHighlight(RGBA? content = null, RGBA? padding = null, RGBA? border = null, RGBA? margin = null, bool showInfo = true)
{
    public record struct RGBA(double a)
    {
    }

    public enum Layer
    {
        content,
        padding,
        border,
        margin,
    }

    public Dictionary<string, Any> protocolValue
    {
        get
        {
            Dictionary<string, Any> config = new Dictionary<string, Any> { ["showInfo"] = (showInfo && DeveloperElementsSettings.detailedInspectTooltip) };
            if ((content is { } __swiftOptional11))
            {
                config["contentColor"] = __swiftOptional11.protocolValue;
            }
            if ((padding is { } __swiftOptional12))
            {
                config["paddingColor"] = __swiftOptional12.protocolValue;
            }
            if ((border is { } __swiftOptional13))
            {
                config["borderColor"] = __swiftOptional13.protocolValue;
            }
            if ((margin is { } __swiftOptional14))
            {
                config["marginColor"] = __swiftOptional14.protocolValue;
            }
            return config;
        }
    }
}
