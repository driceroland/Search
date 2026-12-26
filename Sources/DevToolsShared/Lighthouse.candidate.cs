// Generated from Sources/DevToolsShared/Lighthouse.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsShared;

internal enum LighthouseCategory
{
    performance,
    accessibility,
    bestPractices,
    seo,
}

internal static class LighthouseCategoryRawValues
{
    public static string RawValue(LighthouseCategory value) => value switch
    {
        LighthouseCategory.performance => "performance",
        LighthouseCategory.accessibility => "accessibility",
        LighthouseCategory.bestPractices => "best-practices",
        LighthouseCategory.seo => "seo",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum LighthouseMode
{
    navigation,
    snapshot,
}

internal static class LighthouseModeRawValues
{
    public static string RawValue(LighthouseMode value) => value switch
    {
        LighthouseMode.navigation => "navigation",
        LighthouseMode.snapshot => "snapshot",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum LighthouseFormFactor
{
    mobile,
    desktop,
}

internal static class LighthouseFormFactorRawValues
{
    public static string RawValue(LighthouseFormFactor value) => value switch
    {
        LighthouseFormFactor.mobile => "mobile",
        LighthouseFormFactor.desktop => "desktop",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum LighthouseMetric
{
    fcp,
    lcp,
    tbt,
    cls,
    si,
}

internal static class LighthouseMetricRawValues
{
    public static string RawValue(LighthouseMetric value) => value switch
    {
        LighthouseMetric.fcp => "first-contentful-paint",
        LighthouseMetric.lcp => "largest-contentful-paint",
        LighthouseMetric.tbt => "total-blocking-time",
        LighthouseMetric.cls => "cumulative-layout-shift",
        LighthouseMetric.si => "speed-index",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class LighthouseScoring
{
    public static double erf(double x)
    {
        double sign = ((x > 0) ? 1 : (((x < 0) ? (-1) : 0)));
        var value = Math.Abs(x);
        var t = (1 / ((1 + (0.3275911 * value))));
        var y = (t * ((0.254829592 + (t * ((-(0.284496736 + (t * ((1.421413741 + (t * ((-(1.453152027 + (t * 1.061405429)))))))))))))));
        return (sign * ((1 - (y * exp))((-(value * value)))));
    }

    public static double wasted(double ms)
    {
        return ((((ms <= 0) ? 1 : (ms < 300)) ? 0.9 : (ms < 750)) ? 0.65 : 0);
    }
}

internal record struct LighthouseNode
{
    public string snippet;

    public string selector;

    public string label;

    public LighthouseNode(string snippet, string selector = "", string label = "")
    {
        this.snippet = snippet;
        this.selector = selector;
        this.label = label;
    }
}

internal record struct LighthouseItem(LighthouseNode? node = null, string? url = null, string? text = null, double? bytes = null, double? ms = null);

internal record struct LighthouseAudit(string id, double? score, Display display, double? value, string? unit, string? displayValue, List<LighthouseItem> items, string? explanation, double? savingsMs, double? savingsBytes)
{
    public enum Display
    {
        numeric,
        binary,
        notApplicable,
        informative,
        error,
    }

    public static class DisplayRawValues
    {
        public static string RawValue(Display value) => value switch
        {
            Display.numeric => "numeric",
            Display.binary => "binary",
            Display.notApplicable => "notApplicable",
            Display.informative => "informative",
            Display.error => "error",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public LighthouseCatalog.Entry? entry
    {
        get
        {
            return LighthouseCatalog.byID[id];
        }
    }

    public bool passed
    {
        get
        {
            return (((score ?? 0)) >= 0.9);
        }
    }
}

internal record struct LighthouseReport(string url, DateTimeOffset fetched, LighthouseMode mode, LighthouseFormFactor form, List<LighthouseCategory> categories, Dictionary<string, LighthouseAudit> audits, string userAgent, double devicePixelRatio, List<string> warnings, double duration)
{
    public List<LighthouseAudit> audits(LighthouseCategory @in)
    {
        return LighthouseCatalog.refs(@in).compactMap((__swiftArg1_0) => audits[__swiftArg1_0.id]);
    }
}

internal static class LighthouseCatalog
{
    public record struct Ref(LighthouseCategory category, double weight, string group)
    {
        public LighthouseCategory category { get; init; } = category;
        public double weight { get; init; } = weight;
        public string group { get; init; } = group;
    }

    public record struct Entry(string id, string title, string failureTitle, string description, List<Ref> refs, bool load = false)
    {
        public string id { get; init; } = id;
        public string title { get; init; } = title;
        public string failureTitle { get; init; } = failureTitle;
        public string description { get; init; } = description;
        public List<Ref> refs { get; init; } = refs;
    }

    public static readonly Dictionary<string, string> groups = new Dictionary<string, string> { ["metrics"] = "Metrics", ["load-opportunities"] = "Opportunities", ["diagnostics"] = "Diagnostics", ["a11y-names-labels"] = "Names and labels", ["a11y-aria"] = "ARIA", ["a11y-color-contrast"] = "Contrast", ["a11y-navigation"] = "Navigation", ["a11y-language"] = "Internationalization and localization", ["a11y-tables-lists"] = "Tables and lists", ["a11y-best-practices"] = "Best practices", ["best-practices-trust-safety"] = "Trust and Safety", ["best-practices-ux"] = "User Experience", ["best-practices-browser-compat"] = "Browser Compatibility", ["best-practices-general"] = "General", ["seo-mobile"] = "Mobile Friendly", ["seo-content"] = "Content Best Practices", ["seo-crawl"] = "Crawling and Indexing" };

    public static List<(string id, double weight, string group)> refs(LighthouseCategory category)
    {
        return entries.flatMap((entry) => entry.refs.filter((__swiftArg4_0) => (__swiftArg4_0.category == category)).map((__swiftArg5_0) => (entry.id, __swiftArg5_0.weight, __swiftArg5_0.group)));
    }
}

internal static class LighthouseJSON
{
    public static readonly string version = "12.0.0";

    public static readonly string note = "Search Developer Tools Lite's own implementation of a subset of Lighthouse's audits, run on WebKit; not Lighthouse itself.";
}
