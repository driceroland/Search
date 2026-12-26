// Generated from Sources/DevToolsFull/DeveloperApplication.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperApplicationSection
{
    manifest,
    workers,
    storage,
    local,
    session,
    indexedDB,
    cookies,
    caches,
    fileSystem,
    frames,
}

internal static class DeveloperApplicationSectionRawValues
{
    public static string RawValue(DeveloperApplicationSection value) => value switch
    {
        DeveloperApplicationSection.manifest => "Manifest",
        DeveloperApplicationSection.workers => "Service workers",
        DeveloperApplicationSection.storage => "Storage",
        DeveloperApplicationSection.local => "Local storage",
        DeveloperApplicationSection.session => "Session storage",
        DeveloperApplicationSection.indexedDB => "IndexedDB",
        DeveloperApplicationSection.cookies => "Cookies",
        DeveloperApplicationSection.caches => "Cache storage",
        DeveloperApplicationSection.fileSystem => "Origin private file system",
        DeveloperApplicationSection.frames => "Frames",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperApplicationQuery(DeveloperApplicationSection section, string? database = null, string? store = null, string? cache = null, string? index = null, string? startKey = null, string? frame = null, string? resource = null, long skip = 0, string? origin = null)
{
    public static readonly long pageSize = 50;
}

internal record struct DeveloperApplicationItem(string name)
{
    public string name { get; init; } = name;
    private readonly DeveloperApplicationValue.Document document;

    private readonly Kind kind;
}

internal record struct DeveloperCookieDraft(string name = "", string value = "", string domain = "", string path = "/", DateTimeOffset? expires = null, bool httpOnly = false, bool secure = false, string sameSite = "");

internal record struct DeveloperStorageOverview(double? usage, double? quota, bool? persisted, List<(string, long?)> counts, DeveloperStorageBreakdown? breakdown, List<(string name, double? bytes, bool approximate)> sizes)
{
    public double? usage { get; init; } = usage;
    public double? quota { get; init; } = quota;
    public bool? persisted { get; init; } = persisted;
    public List<(string, long?)> counts { get; init; } = counts;
}

internal enum DeveloperSiteData
{
    workers,
    storage,
    indexedDB,
    cookies,
    caches,
}

internal static class DeveloperSiteDataRawValues
{
    public static string RawValue(DeveloperSiteData value) => value switch
    {
        DeveloperSiteData.workers => "Unregister service workers",
        DeveloperSiteData.storage => "Local and session storage",
        DeveloperSiteData.indexedDB => "IndexedDB",
        DeveloperSiteData.cookies => "Cookies",
        DeveloperSiteData.caches => "Cache storage",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperApplicationValue(string name)
{
    public string name { get; init; } = name;
    private readonly Document document;

    private readonly Entry entry;

    private record struct Document(ObjectIdentifier session, Uri address, Uri origin, string id, string? frameOrigin = null, Uri? frameAddress = null)
    {
        public ObjectIdentifier session { get; init; } = session;
        public Uri address { get; init; } = address;
        public Uri origin { get; init; } = origin;
        public string id { get; init; } = id;
        public Uri cookieAddress
        {
            get
            {
                return (frameAddress ?? address);
            }
        }
    }

    private struct Cookie
    {
        public readonly string name;

        public readonly string domain;

        public readonly string path;

        public Cookie(HTTPCookie cookie)
        {
            name = cookie.name;
            domain = cookie.domain.lowercased();
            path = cookie.path;
        }
    }
}

internal struct DeveloperApplicationSnapshot
{
    public record struct Row(long id, List<string> values, DeveloperApplicationValue? editableValue, DeveloperApplicationItem? item, List<List<string>> details)
    {
        public long id { get; init; } = id;
        public List<string> values { get; init; } = values;
        public DeveloperApplicationValue? editableValue { get; init; } = editableValue;
    }

    public readonly List<string> columns;

    public readonly List<Row> rows;

    public readonly string? note;

    public long skip = 0;

    public bool hasMore = false;

    public long? total;

    public DeveloperApplicationItem? container;

    public DeveloperManifestReport? manifest;

    public string? preview;

    public Data? previewImage;

    public bool deletable
    {
        get
        {
            return rows.contains((__swiftArg1_0) => (__swiftArg1_0.item != null));
        }
    }
}

internal static class DeveloperApplication
{
    private static readonly long cookieLimit = 4096;

    private record struct CookieWrite(ObjectIdentifier store, Cookie cookie)
    {
        public ObjectIdentifier store { get; init; } = store;
        public Cookie cookie { get; init; } = cookie;
    }

    public static async Task delete(List<DeveloperApplicationItem> items, DeveloperToolsSession @in)
    {
        foreach (var item in items)
        {
            await delete(item, @in: @in);
        }
    }

    private record struct FrameScope(string origin, Uri address)
    {
        public string origin { get; init; } = origin;
        public Uri address { get; init; } = address;
    }

    private static async Task<string?> frameStorageValue(string origin, bool persistent, string key, DeveloperToolsSession @in)
    {
        return await domStorageItems(origin, persistent: persistent, @in: @in).first((__swiftArg6_0) => (__swiftArg6_0.key == key))?.value;
    }

    private record struct ScriptReply(string id, List<List<string>> rows, List<Any> keys, string? note, bool hasMore, long? total, List<List<List<string>>> details, Dictionary<string, Any>? overview, List<List<string>> indexes, Dictionary<string, Any>? manifest)
    {
        public string id { get; init; } = id;
        public List<List<string>> rows { get; init; } = rows;
        public List<Any> keys { get; init; } = keys;
        public string? note { get; init; } = note;
        public bool hasMore { get; init; } = hasMore;
        public long? total { get; init; } = total;
        public List<List<List<string>>> details { get; init; } = details;
        public Dictionary<string, Any>? overview { get; init; } = overview;
        public List<List<string>> indexes { get; init; } = indexes;
        public Dictionary<string, Any>? manifest { get; init; } = manifest;
    }

    private static bool editable(HTTPCookie cookie, Uri on)
    {
        if (!(DeveloperCookieRules.sends(cookie, to: on, at: DateTimeOffset.UtcNow)))
        {
            return false;
        }
        return (replacingValue(of: cookie, with: cookie.value) != null);
    }

    private static bool sameAttributes(HTTPCookie current, HTTPCookie replacement)
    {
        return (((((((((new Cookie(current) == new Cookie(replacement)) && (current.isSecure == replacement.isSecure)) && (current.isHTTPOnly == replacement.isHTTPOnly)) && (current.isSessionOnly == replacement.isSessionOnly)) && (current.sameSitePolicy == replacement.sameSitePolicy)) && (current.expiresDate == replacement.expiresDate)) && (current.version == replacement.version)) && (current.portList == replacement.portList)) && (!DeveloperCookieRules.partitioned)(replacement));
    }
}
