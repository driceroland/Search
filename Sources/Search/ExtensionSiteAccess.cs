using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial record ExtensionEntry
{
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public ExtensionSiteAccess? SiteAccess { get; init; }
}

/// <summary>Site and API declarations from the manifest of an installed extension.</summary>
public sealed record ExtensionSiteAccess
{
    public IReadOnlyList<string> RequiredHosts { get; init; } = [];
    public IReadOnlyList<string> OptionalHosts { get; init; } = [];
    public IReadOnlyList<ExtensionSiteScript> ContentScripts { get; init; } = [];
    public IReadOnlyList<string> RequiredApis { get; init; } = [];
    public IReadOnlyList<string> OptionalApis { get; init; } = [];

    public static ExtensionSiteAccess? Read(JsonElement manifest)
    {
        if (manifest.ValueKind != JsonValueKind.Object) return null;

        var permissions = Values(manifest, "permissions");
        var optional = Values(manifest, "optional_permissions");
        var scripts = new List<ExtensionSiteScript>();
        if (manifest.TryGetProperty("content_scripts", out var entries) && entries.ValueKind == JsonValueKind.Array)
        {
            foreach (var script in entries.EnumerateArray())
            {
                if (script.ValueKind != JsonValueKind.Object) continue;
                var matches = Values(script, "matches");
                if (matches.Length > 0)
                    scripts.Add(new ExtensionSiteScript(matches, Values(script, "exclude_matches"),
                        Values(script, "include_globs"), Values(script, "exclude_globs")));
            }
        }

        return new ExtensionSiteAccess
        {
            RequiredHosts = Values(manifest, "host_permissions").Concat(permissions.Where(IsPattern)).Distinct(StringComparer.Ordinal).ToArray(),
            OptionalHosts = Values(manifest, "optional_host_permissions").Concat(optional.Where(IsPattern)).Distinct(StringComparer.Ordinal).ToArray(),
            ContentScripts = scripts,
            RequiredApis = permissions.Where(value => !IsPattern(value)).ToArray(),
            OptionalApis = optional.Where(value => !IsPattern(value)).ToArray()
        };
    }

    /// <summary>Compares a web page to manifest declarations for display.</summary>
    public ExtensionSiteRequests RequestsFor(Uri? page)
    {
        if (page is not { IsAbsoluteUri: true, Scheme: "http" or "https" }) return ExtensionSiteRequests.None;

        var result = ExtensionSiteRequests.None;
        if (RequiredHosts.Any(pattern => ExtensionSitePatterns.Matches(pattern, page, usePath: false)))
            result |= ExtensionSiteRequests.RequiredHost;
        if (OptionalHosts.Any(pattern => ExtensionSitePatterns.Matches(pattern, page, usePath: false)))
            result |= ExtensionSiteRequests.OptionalHost;
        if (ContentScripts.Any(script => script.MatchesPage(page)))
            result |= ExtensionSiteRequests.ContentScript;
        return result;
    }

    private static bool IsPattern(string value) => value == "<all_urls>" || value.Contains("://", StringComparison.Ordinal);

    private static string[] Values(JsonElement obj, string name) =>
        obj.TryGetProperty(name, out var array) && array.ValueKind == JsonValueKind.Array
            ? array.EnumerateArray().Where(item => item.ValueKind == JsonValueKind.String)
                .Select(item => item.GetString()!).Where(value => !string.IsNullOrWhiteSpace(value))
                .Distinct(StringComparer.Ordinal).ToArray()
            : [];
}

public sealed record ExtensionSiteScript(IReadOnlyList<string> Matches, IReadOnlyList<string> ExcludeMatches,
    IReadOnlyList<string> IncludeGlobs, IReadOnlyList<string> ExcludeGlobs)
{
    internal bool MatchesPage(Uri page)
    {
        if (!Matches.Any(pattern => ExtensionSitePatterns.Matches(pattern, page, usePath: true)) ||
            ExcludeMatches.Any(pattern => ExtensionSitePatterns.Matches(pattern, page, usePath: true))) return false;

        var url = page.AbsoluteUri;
        return (IncludeGlobs.Count == 0 || IncludeGlobs.Any(pattern => ExtensionSitePatterns.Glob(pattern, url, questionWildcard: true))) &&
            !ExcludeGlobs.Any(pattern => ExtensionSitePatterns.Glob(pattern, url, questionWildcard: true));
    }
}

[Flags]
public enum ExtensionSiteRequests
{
    None = 0,
    RequiredHost = 1,
    OptionalHost = 2,
    ContentScript = 4
}
