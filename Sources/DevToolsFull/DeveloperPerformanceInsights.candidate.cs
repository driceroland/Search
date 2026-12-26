// Generated from Sources/DevToolsFull/DeveloperPerformanceInsights.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperPerformanceInsight(Kind kind, string title, Verdict verdict, string explanation, string? headline, List<Row> rows, List<ClosedRange<double>> ranges, List<long> events)
{
    public Kind kind { get; init; } = kind;
    public string title { get; init; } = title;
    public Verdict verdict { get; init; } = verdict;
    public string explanation { get; init; } = explanation;
    public string? headline { get; init; } = headline;
    public enum Kind
    {
        lcpBreakdown,
        lcpDiscovery,
        inpBreakdown,
        renderBlocking,
        networkDependencyTree,
        documentLatency,
        imageDelivery,
        fontDisplay,
        layoutShifts,
        forcedReflow,
        cacheLifetimes,
        viewport,
        modernHTTP,
        longTasks,
        thirdParties,
        domSize,
        characterSet,
    }

    public static class KindRawValues
    {
        public static string RawValue(Kind value) => value switch
        {
            Kind.lcpBreakdown => "lcpBreakdown",
            Kind.lcpDiscovery => "lcpDiscovery",
            Kind.inpBreakdown => "inpBreakdown",
            Kind.renderBlocking => "renderBlocking",
            Kind.networkDependencyTree => "networkDependencyTree",
            Kind.documentLatency => "documentLatency",
            Kind.imageDelivery => "imageDelivery",
            Kind.fontDisplay => "fontDisplay",
            Kind.layoutShifts => "layoutShifts",
            Kind.forcedReflow => "forcedReflow",
            Kind.cacheLifetimes => "cacheLifetimes",
            Kind.viewport => "viewport",
            Kind.modernHTTP => "modernHTTP",
            Kind.longTasks => "longTasks",
            Kind.thirdParties => "thirdParties",
            Kind.domSize => "domSize",
            Kind.characterSet => "characterSet",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public enum Verdict
    {
        fail,
        info,
        pass,
    }

    public record struct Row(long id, string label, string value, string? detail = null, ClosedRange<double>? range = null, long? @event = null, bool failing = false)
    {
        public long id { get; init; } = id;
        public string label { get; init; } = label;
        public string value { get; init; } = value;
    }

    public string id
    {
        get
        {
            return kind.rawValue;
        }
    }
}

internal static class DeveloperPerformanceInsights
{
    public static readonly double goodLCP = 2_500.0;

    public static readonly double goodINP = 200.0;

    public static readonly double goodCLS = 0.1;

    public static readonly double slowServer = 600.0;

    public static readonly long largeDOM = 1_400;

    public static readonly long deepDOM = 32;

    public static readonly double compressionMinimum = 1_400.0;

    public static List<Insight> all(Profile profile, Uri? page = null)
    {
        var found = new[] { lcpBreakdown(profile, page: page), lcpDiscovery(profile, page: page), inpBreakdown(profile), renderBlocking(profile), networkDependencyTree(profile, page: page), documentLatency(profile, page: page), imageDelivery(profile), fontDisplay(profile), layoutShifts(profile), forcedReflow(profile), cacheLifetimes(profile), viewport(profile), modernHTTP(profile, page: page), longTasks(profile), thirdParties(profile, page: page), domSize(profile), characterSet(profile, page: page) }.compactMap((__swiftArg1_0) => __swiftArg1_0);
        return ranked(found);
    }

    public static string time(double value)
    {
        return DeveloperPerformanceRuler.label(value);
    }

    public static string stripped(string url)
    {
        return (url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? url);
    }

    public static double navigationStart(Profile.NetworkBar document)
    {
        return (document.start - document.redirectTime);
    }

    public static bool isRenderBlockingType(Profile.NetworkBar bar)
    {
        return isRenderBlockingType(type: bar.resourceType, mimeType: bar.mimeType);
    }

    public static bool isRenderBlockingType(string type, string? mimeType)
    {
        if (new[] { "Stylesheet", "StyleSheet", "Script" }.contains(type))
        {
            return true;
        }
        var mime = ((mimeType ?? "")).lowercased();
        return ((mime.contains("css") || mime.contains("javascript")) || mime.contains("ecmascript"));
    }

    public static readonly HashSet<string> scriptTypes = new[] { "FunctionCall", "EvaluateScript" };

    public static double totalBlockingTime(Profile profile)
    {
        return profile.longTasks.reduce(0, (__swiftArg11_0, __swiftArg11_1) => (__swiftArg11_0 + max)(0, (profile.events[__swiftArg11_1].duration - Profile.longTask)));
    }

    public record struct ThirdParty(string site, double transferSize = 0.0, double mainThreadTime = 0.0, long requests = 0)
    {
        public string site { get; init; } = site;
    }
}
