// Generated from Sources/DevToolsFull/DeveloperPerformanceExtensions.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperPerformanceExtensions
{
    public static readonly string type = "PerformanceExtension";

    public static readonly long limit = 2_000;

    public static readonly long textLimit = 200;

    public static readonly long tooltipLimit = 1_000;

    public static readonly long propertyLimit = 50;

    public static readonly long propertyValueLimit = 1_000;

    public static readonly long sizeLimit = 8_192;

    public static readonly long rowLimit = 6;

    public record struct Property(string key, string value)
    {
        public string key { get; init; } = key;
        public string value { get; init; } = value;
    }

    public enum DataType
    {
        trackEntry,
        marker,
    }

    public static class DataTypeRawValues
    {
        public static string RawValue(DataType value) => value switch
        {
            DataType.trackEntry => "track-entry",
            DataType.marker => "marker",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public record struct Detail(DataType dataType, string? track, string? group, string color, string? tooltip, List<Property> properties)
    {
        public DataType dataType { get; init; } = dataType;
        public string? track { get; init; } = track;
        public string? group { get; init; } = group;
        public string color { get; init; } = color;
        public string? tooltip { get; init; } = tooltip;
        public List<Property> properties { get; init; } = properties;
    }

    public record struct RGB(double red, double green, double blue)
    {
        public double red { get; init; } = red;
        public double green { get; init; } = green;
        public double blue { get; init; } = blue;
    }

    public static readonly Dictionary<string, RGB> palette = new Dictionary<string, RGB> { ["primary"] = new RGB(red: 0.10, green: 0.45, blue: 0.91), ["primary-light"] = new RGB(red: 0.54, green: 0.71, blue: 0.97), ["primary-dark"] = new RGB(red: 0.04, green: 0.26, blue: 0.63), ["secondary"] = new RGB(red: 0.35, green: 0.42, blue: 0.53), ["secondary-light"] = new RGB(red: 0.66, green: 0.72, blue: 0.80), ["secondary-dark"] = new RGB(red: 0.20, green: 0.25, blue: 0.33), ["tertiary"] = new RGB(red: 0.12, green: 0.56, blue: 0.24), ["tertiary-light"] = new RGB(red: 0.51, green: 0.79, blue: 0.58), ["tertiary-dark"] = new RGB(red: 0.05, green: 0.40, blue: 0.18), ["error"] = new RGB(red: 0.85, green: 0.19, blue: 0.15), ["warning"] = new RGB(red: 0.98, green: 0.67, blue: 0.0) };

    public static readonly string defaultColor = "primary";

    public static RGB rgb(string name)
    {
        return (palette[name] ?? (palette[defaultColor] ?? new RGB(red: 0.10, green: 0.45, blue: 0.91)));
    }

    public static bool isLight(string name)
    {
        return (name.hasSuffix("-light") || (name == "warning"));
    }

    public record struct PageRecord(string type, double start, double end, Dictionary<string, string> data)
    {
        public string type { get; init; } = type;
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public Dictionary<string, string> data { get; init; } = data;
    }

    public record struct Entry(string name, string source, double start, double end, string color, string? tooltip, List<Property> properties, long row = 0)
    {
        public string name { get; init; } = name;
        public string source { get; init; } = source;
        public double start { get; init; } = start;
        public double end { get; init; } = end;
        public string color { get; init; } = color;
        public string? tooltip { get; init; } = tooltip;
        public List<Property> properties { get; init; } = properties;
        public double duration
        {
            get
            {
                return (end - start);
            }
        }
    }

    public record struct Marker(string name, double time, string color, string? tooltip, List<Property> properties)
    {
        public string name { get; init; } = name;
        public double time { get; init; } = time;
        public string color { get; init; } = color;
        public string? tooltip { get; init; } = tooltip;
        public List<Property> properties { get; init; } = properties;
    }

    public record struct Track(string name, string? group, List<Entry> entries, long rows = 0)
    {
        public string name { get; init; } = name;
        public string? group { get; init; } = group;
    }

    public record struct Selection(long? track, long index)
    {
        public long? track { get; init; } = track;
        public long index { get; init; } = index;
    }

    public record struct Summary(string title, string kind, string source, string? track, string? group, double start, double? duration, string color, string? tooltip, List<Property> properties)
    {
        public string title { get; init; } = title;
        public string kind { get; init; } = kind;
        public string source { get; init; } = source;
        public string? track { get; init; } = track;
        public string? group { get; init; } = group;
        public double start { get; init; } = start;
        public double? duration { get; init; } = duration;
        public string color { get; init; } = color;
        public string? tooltip { get; init; } = tooltip;
        public List<Property> properties { get; init; } = properties;
    }

    public static Marker? marker(Dictionary<string, string> data, double at)
    {
        if (!((data["kind"] == DataType.marker.rawValue)))
        {
            return null;
        }
        return new Marker(name: (data["name"] ?? "Marker"), time: at, color: colorName(data["color"]), tooltip: data["tooltip"], properties: decode(data["properties"]));
    }
}
