// Generated from Sources/DevToolsFull/DeveloperLiveMetrics.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperVitalRating
{
    good,
    needsImprovement,
    poor,
}

internal static class DeveloperVitalRatingRawValues
{
    public static string RawValue(DeveloperVitalRating value) => value switch
    {
        DeveloperVitalRating.good => "Good",
        DeveloperVitalRating.needsImprovement => "Needs improvement",
        DeveloperVitalRating.poor => "Poor",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum DeveloperWebVital
{
    lcp,
    cls,
    inp,
}

internal static class DeveloperWebVitalRawValues
{
    public static string RawValue(DeveloperWebVital value) => value switch
    {
        DeveloperWebVital.lcp => "LCP",
        DeveloperWebVital.cls => "CLS",
        DeveloperWebVital.inp => "INP",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperLiveMetrics
{
    public string? url;

    public bool lcpSupported = false;

    public double? lcp;

    public string? lcpElement;

    public bool clsEstimated = false;

    public double? cls;

    public bool inpSupported = false;

    public double? inp;

    public string? inpEvent;

    public string? inpTarget;

    public long interactions = 0;

    public List<Interaction> interactionLog = new List<Interaction> {  };

    public List<Shift> shiftLog = new List<Shift> {  };

    public record struct Interaction(string name, string? target, double duration, double time);

    public record struct Shift(double time, double value, List<string> elements);

    public DeveloperLiveMetrics()
    {
    }
}

internal sealed class DeveloperLiveMetricsModel : ObservableObject
{
    public DeveloperLiveMetrics? metrics;

    private static readonly string api = "window.__searchDeveloperLoad";

    public static readonly string objectGroup = "search-performance-metrics";

    public WKUserScript? userScript;

    private Task<void, Never>? poll;

    private Uri? address;

    private static Dictionary<ObjectIdentifier, (WeakSession session, DeveloperLiveMetricsModel model)> models = new Dictionary<ObjectIdentifier, (WeakSession session, DeveloperLiveMetricsModel model)> {  };

    public static void closed(DeveloperToolsSession session)
    {
        models.removeValue(forKey: new ObjectIdentifier(session))?.model.detach();
    }

    private DeveloperLiveMetricsModel(DeveloperToolsSession session)
    {
        this.session = session;
    }

    public void detach()
    {
        stopPolling();
        var web = observedWeb;
        removeScript();
        if ((web is { } __swiftOptional2) && (session?.recordingTimeline != true))
        {
            __swiftOptional2.evaluateJavaScript($"(() => {{ const api = {(Self.api)}; return api ? api.stop() : true; }})()", @in: null, @in: Self.world, completionHandler: null);
        }
        metrics = null;
    }

    private void removeScript()
    {
        var web = observedWeb;
        userScript = null;
        observedWeb = null;
        if ((web is { } __swiftOptional3))
        {
            FullPlugin.current?.host?.rearm(__swiftOptional3);
        }
    }

    public void stopPolling()
    {
        poll?.cancel();
        poll = null;
    }

    public static readonly string pageInfo = "(() => {\n    const info = {url: location.href};\n    try {\n        const lcp = performance.getEntriesByType(\"largest-contentful-paint\");\n        const last = lcp[lcp.length - 1];\n        if (last && last.url) info.lcpURL = String(last.url);\n        const element = last && last.element;\n        if (element) {\n            info.lcpTag = String(element.tagName || \"\").toUpperCase();\n            info.lcpLoading = String(element.getAttribute(\"loading\") || \"\").toLowerCase();\n            info.lcpFetchPriority = String(element.getAttribute(\"fetchpriority\") || \"\").toLowerCase();\n        }\n        if (last && last.url) {\n            let preloaded = false;\n            for (const link of document.querySelectorAll(\"link[rel~=preload]\")) {\n                if (link.href === last.url) {\n                    preloaded = true;\n                    const priority = String(link.getAttribute(\"fetchpriority\") || \"\").toLowerCase();\n                    if (priority && !info.lcpFetchPriority) info.lcpFetchPriority = priority;\n                }\n            }\n            info.lcpPreloaded = String(preloaded);\n            const timing = performance.getEntriesByName(last.url, \"resource\")[0];\n            if (timing && timing.initiatorType) info.lcpInitiator = String(timing.initiatorType);\n        }\n    } catch (error) {}\n    try {\n        let viewport = null;\n        for (const meta of document.querySelectorAll(\"meta[name]\")) {\n            if (String(meta.getAttribute(\"name\")).trim().toLowerCase() === \"viewport\") {\n                viewport = String(meta.getAttribute(\"content\") || \"\").slice(0, 500);\n                break;\n            }\n        }\n        info.viewport = JSON.stringify(viewport);\n        info.devicePixelRatio = String(window.devicePixelRatio || 1);\n    } catch (error) {}\n    try {\n        // Character set: the first <meta charset> (or http-equiv\n        // Content-Type with a charset), and how many bytes into the\n        // markup it ends, estimated from the serialized document.\n        let charsetMeta = null;\n        for (const meta of document.querySelectorAll(\"meta[charset], meta[http-equiv]\")) {\n            let charset = meta.getAttribute(\"charset\");\n            if (charset === null) {\n                if (String(meta.getAttribute(\"http-equiv\")).trim().toLowerCase() !== \"content-type\") continue;\n                const match = /charset\\s*=\\s*[\"']?([^\"';\\s]+)/i.exec(meta.getAttribute(\"content\") || \"\");\n                if (!match) continue;\n                charset = match[1];\n            }\n            const doctype = document.doctype ? new XMLSerializer().serializeToString(document.doctype) : \"\";\n            const markup = doctype + document.documentElement.outerHTML;\n            const tag = meta.outerHTML;\n            const at = markup.indexOf(tag);\n            const end = at < 0 ? -1 : new TextEncoder().encode(markup.slice(0, at + tag.length)).length;\n            charsetMeta = {charset: String(charset).trim().slice(0, 60), end: end};\n            break;\n        }\n        info.charsetMeta = JSON.stringify(charsetMeta);\n    } catch (error) {}\n    try {\n        const images = [];\n        for (const img of Array.from(document.images).slice(0, 300)) {\n            const src = img.currentSrc || img.src || \"\";\n            if (!src || src.startsWith(\"data:\")) continue;\n            const rect = img.getBoundingClientRect();\n            images.push({src: src.slice(0, 2000), nw: img.naturalWidth, nh: img.naturalHeight,\n                         dw: Math.round(rect.width), dh: Math.round(rect.height)});\n        }\n        info.pageImages = JSON.stringify(images);\n    } catch (error) {}\n    try {\n        const faces = [];\n        const visit = (rules, base, depth) => {\n            for (const rule of Array.from(rules || [])) {\n                if (faces.length >= 100) return;\n                if (rule.type === 5) {\n                    const style = rule.style;\n                    const src = String(style.getPropertyValue(\"src\") || \"\");\n                    const urls = [];\n                    let at = src.indexOf(\"url(\");\n                    while (at >= 0 && urls.length < 5) {\n                        const close = src.indexOf(\")\", at);\n                        if (close < 0) break;\n                        let address = src.slice(at + 4, close).trim();\n                        if (address[0] === '\"' || address[0] === \"'\") address = address.slice(1, -1);\n                        try { urls.push(new URL(address, base).href.slice(0, 2000)); } catch (error) {}\n                        at = src.indexOf(\"url(\", close);\n                    }\n                    faces.push({family: String(style.getPropertyValue(\"font-family\") || \"\").slice(0, 200),\n                                display: String(style.getPropertyValue(\"font-display\") || \"auto\").toLowerCase(), urls});\n                } else if (depth < 4) {\n                    // @import's sheet, or @media and @supports' rules.\n                    try {\n                        if (rule.styleSheet) visit(rule.styleSheet.cssRules, rule.styleSheet.href || base, depth + 1);\n                        else if (rule.cssRules) visit(rule.cssRules, base, depth + 1);\n                    } catch (error) {}\n                }\n            }\n        };\n        for (const sheet of Array.from(document.styleSheets).slice(0, 200)) {\n            try { visit(sheet.cssRules, sheet.href || location.href, 0); } catch (error) {}\n        }\n        info.fontFaces = JSON.stringify(faces);\n    } catch (error) {}\n    try {\n        const root = document.documentElement;\n        if (root) {\n            let elements = 0, depth = 0, children = 0;\n            const walk = [[root, 1]];\n            while (walk.length && elements < 50000) {\n                const [node, level] = walk.pop();\n                elements += 1;\n                if (level > depth) depth = level;\n                const count = node.childElementCount;\n                if (count > children) children = count;\n                for (let child = node.firstElementChild; child; child = child.nextElementSibling) walk.push([child, level + 1]);\n            }\n            info.domElements = elements;\n            info.domDepth = depth;\n            info.domChildren = children;\n        }\n    } catch (error) {}\n    return info;\n})()";

    public void revealLCP()
    {
        reveal("api.lcpNode()", missing: "The LCP element is no longer in the page.");
    }

    public void revealShiftNode(long index, long node)
    {
        reveal($"api.shiftNode({(index)}, {(node)})", missing: "This node is no longer in the page, or the recording came from another page.");
    }
}

internal struct DeveloperLiveMetricsView : View
{
    private DeveloperLiveMetricsModel model;

    public DeveloperLiveMetricsView(DeveloperToolsSession session)
    {
        model = DeveloperLiveMetricsModel.model(@for: session);
    }

    private View cards
    {
        get
        {
            return new ForEach(DeveloperWebVital.allCases, (vital) => card(vital));
        }
    }
}

internal struct DeveloperLiveLogs : View
{
    public DeveloperLiveLogs() { }

    public DeveloperLiveMetricsModel model;

    public enum Tab
    {
        interactions,
        shifts,
    }

    public static class TabRawValues
    {
        public static string RawValue(Tab value) => value switch
        {
            Tab.interactions => "Interactions",
            Tab.shifts => "Layout shifts",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static string milliseconds(double value)
    {
        return ((value >= 1000) ? new String(format: "%.2f s", (value / 1000)) : $"{(checked((long)(value.rounded())))} ms");
    }
}
