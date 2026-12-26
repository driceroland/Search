// Generated from Sources/DevToolsShared/DeviceToolbar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsShared;

internal record struct EmulatedDevice(string title, long width, long height, double scale, string userAgent)
{
    public string title { get; init; } = title;
    public long width { get; init; } = width;
    public long height { get; init; } = height;
    public double scale { get; init; } = scale;
    public string userAgent { get; init; } = userAgent;
    public string id
    {
        get
        {
            return title;
        }
    }

    public static readonly string iPhone = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";

    public static readonly string iPad = "Mozilla/5.0 (iPad; CPU OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";

    public static string android(string model)
    {
        return $"Mozilla/5.0 (Linux; Android 14; {(model)}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36";
    }

    public static EmulatedDevice? named(string title)
    {
        return all.first((__swiftArg1_0) => (__swiftArg1_0.title == title));
    }
}

internal enum ColorSchemeEmulation
{
    none,
    light,
    dark,
}

internal static class ColorSchemeEmulationRawValues
{
    public static string RawValue(ColorSchemeEmulation value) => value switch
    {
        ColorSchemeEmulation.none => "none",
        ColorSchemeEmulation.light => "light",
        ColorSchemeEmulation.dark => "dark",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum VisionDeficiency
{
    none,
    blurred,
    protanopia,
    deuteranopia,
    tritanopia,
    achromatopsia,
}

internal static class VisionDeficiencyRawValues
{
    public static string RawValue(VisionDeficiency value) => value switch
    {
        VisionDeficiency.none => "none",
        VisionDeficiency.blurred => "blurred",
        VisionDeficiency.protanopia => "protanopia",
        VisionDeficiency.deuteranopia => "deuteranopia",
        VisionDeficiency.tritanopia => "tritanopia",
        VisionDeficiency.achromatopsia => "achromatopsia",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct SensorLocation(string title, double latitude, double longitude, double accuracy = 150)
{
    public string title { get; init; } = title;
    public double latitude { get; init; } = latitude;
    public double longitude { get; init; } = longitude;
    public string id
    {
        get
        {
            return title;
        }
    }
}

internal record struct SensorOrientation(string title, double alpha, double beta, double gamma)
{
    public string title { get; init; } = title;
    public double alpha { get; init; } = alpha;
    public double beta { get; init; } = beta;
    public double gamma { get; init; } = gamma;
    public string id
    {
        get
        {
            return title;
        }
    }
}

internal sealed class DeviceEmulation : ObservableObject
{
    public bool on = false;

    public string? device;

    public long width = 390;

    public long height = 844;

    public bool landscape = false;

    public bool reducedMotion = false;

    public bool autoDark = false;

    public bool noLocalFonts = false;

    public SensorLocation? location;

    public bool locationUnavailable = false;

    public SensorOrientation? orientation;

    public static readonly string key = "device";

    public EmulatedDevice? emulated
    {
        get
        {
            return device.flatMap(EmulatedDevice.named);
        }
    }

    public CGSize size
    {
        get
        {
            var w = (emulated?.width ?? width);
            var h = (emulated?.height ?? height);
            return (landscape ? new CGSize(width: h, height: w) : new CGSize(width: w, height: h));
        }
    }

    public string? userAgent
    {
        get
        {
            return (on ? emulated?.userAgent : null);
        }
    }

    public bool sensing
    {
        get
        {
            return (on && ((((location != null) || locationUnavailable) || (orientation != null))));
        }
    }

    private void save()
    {
        Dictionary<string, Any> kept = new Dictionary<string, Any> { ["width"] = width, ["height"] = height };
        if ((device is { } __swiftOptional4))
        {
            kept["device"] = __swiftOptional4;
        }
        session?.keep(kept, Self.key);
    }

    public static long clamp(long value)
    {
        return Math.Min(4096, Math.Max(50, value));
    }

    private string? agentSet;

    private bool sensorsSet = false;

    private bool applied = false;

    private static readonly Dictionary<string, Any> normalRendering = new Dictionary<string, Any> { ["motion"] = false, ["filter"] = "", ["matrix"] = "", ["autoDark"] = false, ["noLocalFonts"] = false };

    public static readonly string renderingBody = "if (!window.__searchDeveloperRendering && !motion && !filter && !autoDark && !noLocalFonts) return true;\nconst state = window.__searchDeveloperRendering || (window.__searchDeveloperRendering = {\n    rules: new Map(), fonts: new Map(),\n});\nstate.motion = motion;\nstate.noLocalFonts = noLocalFonts;\nstate.visionFilter = filter;\nstate.autoDark = autoDark;\nconst swap = (text) => text\n    .replace(/\\(\\s*prefers-reduced-motion\\s*:\\s*reduce\\s*\\)/gi, \"(min-width: 0px)\")\n    .replace(/\\(\\s*prefers-reduced-motion\\s*:\\s*no-preference\\s*\\)/gi, \"(max-width: -1px)\")\n    .replace(/\\(\\s*prefers-reduced-motion\\s*\\)/gi, \"(min-width: 0px)\");\n// Split the CSSOM source list at commas outside strings and functions.\nconst withoutLocal = (src) => {\n    const parts = [];\n    let start = 0, depth = 0, quote = \"\";\n    for (let i = 0; i < src.length; i++) {\n        const c = src[i];\n        if (c === \"\\\\\") { i++; continue; }\n        if (quote) { if (c === quote) quote = \"\"; continue; }\n        if (c === '\"' || c === \"'\") quote = c;\n        else if (c === \"(\") depth++;\n        else if (c === \")\") depth--;\n        else if (c === \",\" && !depth) { parts.push(src.slice(start, i)); start = i + 1; }\n    }\n    parts.push(src.slice(start));\n    const kept = parts.map((part) => part.trim()).filter((part) => !/^local\\s*\\(/i.test(part));\n    if (kept.length === parts.length) return src;\n    return kept.length ? kept.join(\", \") : 'url(\"data:font/woff2;base64,\")';\n};\nconst undoFont = (style, edit) => {\n    if (style.getPropertyValue(\"src\") === edit.last) style.setProperty(\"src\", edit.source);\n};\nconst sweep = () => {\n    const sheets = new Set(), fonts = new Set();\n    const visit = (rules, depth) => {\n        if (!rules || depth > 8) return;\n        for (const rule of rules) {\n            if (state.motion && rule instanceof CSSMediaRule && !state.rules.has(rule)) {\n                const text = rule.media.mediaText;\n                if (/prefers-reduced-motion/i.test(text)) {\n                    state.rules.set(rule, text);\n                    try { rule.media.mediaText = swap(text); } catch (e) {}\n                }\n            }\n            if (state.noLocalFonts && rule instanceof CSSFontFaceRule) {\n                const style = rule.style, source = style.getPropertyValue(\"src\");\n                fonts.add(style);\n                if (state.fonts.get(style)?.last !== source) {\n                    const wanted = withoutLocal(source);\n                    if (source !== wanted) {\n                        style.setProperty(\"src\", wanted);\n                        state.fonts.set(style, { source, last: style.getPropertyValue(\"src\") });\n                    } else {\n                        state.fonts.delete(style);\n                    }\n                }\n            }\n            if (rule instanceof CSSImportRule && rule.styleSheet) walk(rule.styleSheet, depth + 1);\n            else if (rule.cssRules) visit(rule.cssRules, depth + 1);\n        }\n    };\n    const walk = (sheet, depth) => {\n        if (sheets.has(sheet)) return;\n        sheets.add(sheet);\n        try { visit(sheet.cssRules, depth); } catch (e) {}\n    };\n    for (const sheet of [...document.styleSheets, ...document.adoptedStyleSheets]) walk(sheet, 0);\n    for (const [style, edit] of state.fonts) {\n        if (fonts.has(style)) continue;\n        undoFont(style, edit);\n        state.fonts.delete(style);\n    }\n};\nif (!motion) {\n    for (const [rule, text] of state.rules) {\n        try { rule.media.mediaText = text; } catch (e) {}\n    }\n    state.rules.clear();\n}\nif (!noLocalFonts) {\n    for (const [style, edit] of state.fonts) undoFont(style, edit);\n    state.fonts.clear();\n}\nif (motion || noLocalFonts) {\n    sweep();\n    if (!state.watch) {\n        state.watch = new MutationObserver(sweep);\n        state.watch.observe(document.documentElement, { childList: true, subtree: true });\n        state.load = sweep;\n        document.addEventListener(\"load\", state.load, true);\n    }\n} else if (state.watch) {\n    state.watch.disconnect();\n    document.removeEventListener(\"load\", state.load, true);\n    state.watch = null;\n    state.load = null;\n}\n\nconst root = document.documentElement;\nif (state.svg) { state.svg.remove(); state.svg = null; }\nif (filter) {\n    if (matrix) {\n        const ns = \"http://www.w3.org/2000/svg\";\n        const svg = document.createElementNS(ns, \"svg\");\n        svg.setAttribute(\"aria-hidden\", \"true\");\n        svg.setAttribute(\"style\", \"position:absolute;width:0;height:0;overflow:hidden\");\n        const made = document.createElementNS(ns, \"filter\");\n        made.setAttribute(\"id\", \"search-developer-vision\");\n        made.setAttribute(\"color-interpolation-filters\", \"linearRGB\");\n        const colors = document.createElementNS(ns, \"feColorMatrix\");\n        colors.setAttribute(\"type\", \"matrix\");\n        colors.setAttribute(\"values\", matrix);\n        made.appendChild(colors);\n        svg.appendChild(made);\n        root.appendChild(svg);\n        state.svg = svg;\n    }\n}\n\n// Give a light page a dark rendering, but keep a site's own dark theme.\n// A constructed stylesheet cancels the inversion on media without a\n// node or attribute that a site's own stylesheet can match.\nconst alreadyDark = (root) => {\n    if (/\\bdark\\b/.test(getComputedStyle(root).colorScheme || \"\")) return true;\n    const meta = document.querySelector('meta[name=\"color-scheme\" i]');\n    if (/\\bdark\\b/.test(meta?.content || \"\")) return true;\n    for (const element of [root, document.body]) {\n        if (!element) continue;\n        const rgb = /rgba?\\(([^)]+)\\)/.exec(getComputedStyle(element).backgroundColor);\n        if (!rgb) continue;\n        const [r, g, b, alpha = 1] = rgb[1].split(/[ ,/]+/).filter(Boolean).map(Number);\n        if (alpha > 0) return 0.2126 * r + 0.7152 * g + 0.0722 * b < 102;\n    }\n    return false;\n};\nconst matchesFilter = (edit) => edit.style.getPropertyValue(\"filter\") === edit.last\n    && edit.style.getPropertyPriority(\"filter\") === \"important\";\nconst syncDark = () => {\n    const root = document.documentElement;\n    if (!root) return;\n    const dark = state.autoDark && !alreadyDark(root);\n    const currentSheets = document.adoptedStyleSheets;\n    if (dark) {\n        if (!state.darkMedia) {\n            state.darkMedia = new CSSStyleSheet();\n            state.darkMedia.replaceSync(\"img, video, canvas, iframe, embed, object, [style*='background-image'] \"\n                + \"{ filter: hue-rotate(180deg) invert(1) !important; }\");\n        }\n        if (!currentSheets.includes(state.darkMedia)) document.adoptedStyleSheets = [...currentSheets, state.darkMedia];\n    } else if (state.darkMedia) {\n        document.adoptedStyleSheets = currentSheets.filter((sheet) => sheet !== state.darkMedia);\n        state.darkMedia = null;\n    }\n\n    const style = root.style, next = [state.visionFilter, dark ? \"invert(1) hue-rotate(180deg)\" : \"\"]\n        .filter(Boolean).join(\" \");\n    const prior = state.rootFilter;\n    if (prior && (prior.style !== style || !next)) {\n        if (matchesFilter(prior)) prior.style.setProperty(\"filter\", prior.original, prior.priority);\n        state.rootFilter = null;\n    }\n    if (!next) return;\n    if (!state.rootFilter || !matchesFilter(state.rootFilter)) {\n        state.rootFilter = { style, original: style.getPropertyValue(\"filter\"), priority: style.getPropertyPriority(\"filter\") };\n    }\n    if (state.rootFilter.requested !== next) {\n        style.setProperty(\"filter\", next, \"important\");\n        state.rootFilter.last = style.getPropertyValue(\"filter\");\n        state.rootFilter.requested = next;\n    }\n};\nsyncDark();\nif (autoDark && !state.darkTimer) state.darkTimer = setInterval(syncDark, 500);\nif (!autoDark && state.darkTimer) {\n    clearInterval(state.darkTimer);\n    state.darkTimer = null;\n}\nif (!motion && !filter && !autoDark && !noLocalFonts) delete window.__searchDeveloperRendering;\nreturn true;";

    public static readonly string sensorsBody = "if (v.position || v.unavailable) {\n    const fix = () => {\n        const p = v.position;\n        const coords = { latitude: p.latitude, longitude: p.longitude, accuracy: p.accuracy,\n            altitude: null, altitudeAccuracy: null, heading: null, speed: null };\n        coords.toJSON = () => Object.assign({}, coords);\n        const position = { coords, timestamp: Date.now() };\n        position.toJSON = () => ({ coords: coords.toJSON(), timestamp: position.timestamp });\n        return position;\n    };\n    const answer = (success, failure) => setTimeout(() => {\n        if (v.unavailable) {\n            if (typeof failure === \"function\") failure({ code: 2, message: \"Position unavailable\",\n                PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });\n        } else if (typeof success === \"function\") {\n            success(fix());\n        }\n    }, 0);\n    let watches = 0;\n    const own = (name, value) => Object.defineProperty(Geolocation.prototype, name,\n        { value, writable: true, configurable: true, enumerable: true });\n    if (typeof Geolocation === \"function\") {\n        own(\"getCurrentPosition\", function getCurrentPosition(success, failure) { answer(success, failure); });\n        own(\"watchPosition\", function watchPosition(success, failure) { answer(success, failure); return ++watches; });\n        own(\"clearWatch\", function clearWatch() {});\n    }\n}\nif (v.orientation) {\n    const o = v.orientation;\n    const fire = () => {\n        let event = null;\n        try {\n            event = new DeviceOrientationEvent(\"deviceorientation\", { alpha: o.alpha, beta: o.beta, gamma: o.gamma, absolute: false });\n        } catch (e) {}\n        // This WebKit may have no such event, or one that keeps no values.\n        if (!event || event.alpha !== o.alpha) {\n            event = new Event(\"deviceorientation\");\n            for (const key of [\"alpha\", \"beta\", \"gamma\"]) Object.defineProperty(event, key, { value: o[key], enumerable: true });\n            Object.defineProperty(event, \"absolute\", { value: false, enumerable: true });\n        }\n        window.dispatchEvent(event);\n    };\n    if (document.readyState === \"complete\") fire(); else window.addEventListener(\"load\", fire, { once: true });\n    setInterval(fire, 1000);\n}";
}

internal struct DeviceBar : View
{
    public DeviceEmulation device;
}

private struct SizeField : View
{
    public SizeField() { }

    public long value;

    private string text = "";
}
