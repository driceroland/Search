// Generated from Sources/DevToolsFull/DeveloperApplicationManifest.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperManifestIcon
{
    public readonly string url;

    public readonly string sizes;

    public readonly string purpose;

    public readonly string type;

    public readonly long? width;

    public readonly long? height;

    public readonly bool failed;

    public readonly Data? thumbnail;

    public string id
    {
        get
        {
            return ((((url + "\n") + sizes) + "\n") + purpose);
        }
    }

    public DeveloperManifestIcon(string url, string sizes = "", string purpose = "", string type = "", long? width = null, long? height = null, bool failed = false, Data? thumbnail = null)
    {
        this.url = url;
        this.sizes = sizes;
        this.purpose = purpose;
        this.type = type;
        this.width = width;
        this.height = height;
        this.failed = failed;
        this.thumbnail = thumbnail;
    }

    public bool supportedFormat
    {
        get
        {
            var type = type.lowercased();
            if ((!type.isEmpty))
            {
                return new[] { "image/png", "image/svg+xml", "image/webp" }.contains(type);
            }
            var path = (new URL(@string: url)?.pathExtension.lowercased() ?? "");
            return new[] { "png", "svg", "webp" }.contains(path);
        }
    }
}

internal record struct DeveloperManifestColour
{
    public readonly double red;

    public readonly double green;

    public readonly double blue;

    public readonly double alpha;
}

internal record struct DeveloperManifestProtocolHandler(string protocolName, string url)
{
    public string protocolName { get; init; } = protocolName;
    public string url { get; init; } = url;
    public string id
    {
        get
        {
            return ((protocolName + "\n") + url);
        }
    }
}

internal record struct DeveloperManifestShortcut(string name, string shortName, string description, string url, List<DeveloperManifestIcon> icons)
{
    public string name { get; init; } = name;
    public string shortName { get; init; } = shortName;
    public string description { get; init; } = description;
    public string url { get; init; } = url;
    public List<DeveloperManifestIcon> icons { get; init; } = icons;
    public string id
    {
        get
        {
            return ((name + "\n") + url);
        }
    }
}

internal record struct DeveloperManifestScreenshot(DeveloperManifestIcon image, string formFactor, string label, string platform)
{
    public DeveloperManifestIcon image { get; init; } = image;
    public string formFactor { get; init; } = formFactor;
    public string label { get; init; } = label;
    public string platform { get; init; } = platform;
    public string id
    {
        get
        {
            return image.id;
        }
    }
}

internal record struct DeveloperManifestReport(List<string> errors, List<string> installability, List<DeveloperManifestIcon> icons, string? name, string? shortName, string? description, string? appID, string? recommendedID, string? startURL, string? themeColor, DeveloperManifestColour? themeColour, string? backgroundColor, DeveloperManifestColour? backgroundColour, string? orientation, string? display, List<string> displayOverride, string? scope, List<DeveloperManifestProtocolHandler> protocolHandlers, List<DeveloperManifestShortcut> shortcuts, List<DeveloperManifestScreenshot> screenshots)
{
    public bool windowControlsOverlay
    {
        get
        {
            return displayOverride.contains("window-controls-overlay");
        }
    }

    public static readonly long smallestIcon = 144;

    public static readonly HashSet<string> installableDisplays = new[] { "standalone", "fullscreen", "minimal-ui", "window-controls-overlay" };

    public static readonly HashSet<string> displays = new[] { "fullscreen", "standalone", "minimal-ui", "browser" };

    public static bool suitable(DeveloperManifestIcon icon)
    {
        if (!((!icon.failed) && icon.supportedFormat))
        {
            return false;
        }
        var purposes = icon.purposes;
        if (!((purposes.isEmpty || purposes.contains("any"))))
        {
            return false;
        }
        return icon.declared.contains((size) => { if (!((size is { } __swiftOptional1))) {     return true; } return ((__swiftOptional1.width == __swiftOptional1.height) && (__swiftOptional1.width >= smallestIcon)); });
    }

    private static bool sameOrigin(Uri url, Uri? document)
    {
        if (!((document is { } __swiftOptional3)))
        {
            return true;
        }
        return (DeveloperApplication.origin(of: url) == DeveloperApplication.origin(of: __swiftOptional3));
    }

    public static bool within(Uri url, Uri scope)
    {
        if (!((DeveloperApplication.origin(of: url) == DeveloperApplication.origin(of: scope))))
        {
            return false;
        }
        var path = (url.path.isEmpty ? "/" : url.path);
        var prefix = (scope.path.isEmpty ? "/" : scope.path);
        if (scope.absoluteString.hasSuffix("/") && (!prefix.hasSuffix)("/"))
        {
            prefix += "/";
        }
        return (path.hasPrefix(prefix) || ((path + "/") == prefix));
    }
}

internal record struct DeveloperManifestView(List<DeveloperApplicationSnapshot.Row> rows, DeveloperManifestReport report) : View
{
    public List<DeveloperApplicationSnapshot.Row> rows { get; init; } = rows;
    public DeveloperManifestReport report { get; init; } = report;
    private bool safeArea = false;

    private string testedProtocol = "";

    private string testInput = "";

    private string? testedURL;

    public static bool sectioned(string label)
    {
        HashSet<string> shown = new[] { "Name", "Short name", "Description", "Display", "Orientation", "Theme color", "Background color", "ID", "Start URL", "Scope", "Display override" };
        return (((shown.contains(label) || label.hasPrefix("Icon")) || label.hasPrefix("Screenshot")) || label.hasPrefix("Shortcut"));
    }

    private void testProtocol()
    {
        var handler = (report.protocolHandlers.first((__swiftArg8_0) => (__swiftArg8_0.protocolName == testedProtocol)) ?? report.protocolHandlers.first);
        testedURL = handler?.open(testInput);
    }
}
