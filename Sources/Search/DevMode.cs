using System.Globalization;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName(DevMode.LocalKey)]
    public bool DeveloperLocal { get; set; } = true;

    private Dictionary<string, bool>? developerSites;

    [JsonPropertyName(DevMode.SitesKey), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Dictionary<string, bool>? DeveloperSites
    {
        get => developerSites;
        set
        {
            developerSites = value is { Count: > 0 } ? new(StringComparer.OrdinalIgnoreCase) : null;
            if (developerSites is null || value is null) return;
            foreach (var (host, on) in value) developerSites[host] = on;
        }
    }
}

public sealed class DevMode(Func<Preferences> preferences)
{
    public const string LocalKey = "developer.local";
    public const string SitesKey = "developer.sites";

    private readonly Dictionary<string, bool> privateSites = new(StringComparer.Ordinal);
    private readonly HashSet<string> cacheOff = new(StringComparer.Ordinal);

    public static string? Host(Uri? url) =>
        url is { IsAbsoluteUri: true, Scheme: "http" or "https" } && url.IdnHost.Length != 0
            ? url.IdnHost.Trim('[', ']').ToLowerInvariant() : null;

    public static bool IsLocal(string host)
    {
        host = host.ToLowerInvariant();
        if (host.EndsWith('.')) host = host[..^1];
        if (host.StartsWith('[') && host.EndsWith(']')) host = host[1..^1];
        if (host is "localhost" or "::1" or "0.0.0.0" || host.EndsWith(".localhost", StringComparison.Ordinal) ||
            host.EndsWith(".test", StringComparison.Ordinal)) return true;
        var parts = host.Split('.');
        return parts.Length == 4 && parts[0] == "127" && parts.All(part => part.Length is > 0 and <= 3 &&
            part.All(char.IsAsciiDigit) && byte.TryParse(part, NumberStyles.None, CultureInfo.InvariantCulture, out _));
    }

    public bool IsOn(Uri? url, bool isPrivate)
    {
        if (Host(url) is not { } host) return false;
        if (isPrivate && privateSites.TryGetValue(host, out var privateChoice)) return privateChoice;
        var prefs = preferences();
        if (prefs.DeveloperSites?.TryGetValue(host, out var choice) == true) return choice;
        return prefs.DeveloperLocal && IsLocal(host);
    }

    public void Set(bool on, Uri? url, bool isPrivate)
    {
        if (Host(url) is not { } host) return;
        if (isPrivate)
        {
            privateSites[host] = on;
            return;
        }
        var prefs = preferences();
        if (on == (prefs.DeveloperLocal && IsLocal(host)))
        {
            if (prefs.DeveloperSites is not { } choices) return;
            choices.Remove(host);
            if (choices.Count == 0) prefs.DeveloperSites = null;
        }
        else
        {
            if (prefs.DeveloperSites is null) prefs.DeveloperSites = new() { [host] = on };
            else prefs.DeveloperSites[host] = on;
        }
    }

    public bool SkipsCache(Uri? url) => Host(url) is { } host && cacheOff.Contains(host);

    public void SetSkipsCache(bool on, Uri? url)
    {
        if (Host(url) is not { } host) return;
        if (on) cacheOff.Add(host);
        else cacheOff.Remove(host);
    }

    public static (string Scheme, string Authority, string Tail) BarAddress(Uri url)
    {
        var authority = url.HostNameType == UriHostNameType.IPv6 ? url.Host : url.IdnHost;
        if (!url.IsDefaultPort) authority += ":" + url.Port.ToString(CultureInfo.InvariantCulture);
        return (url.Scheme + "://", authority, url.PathAndQuery + url.Fragment);
    }
}
