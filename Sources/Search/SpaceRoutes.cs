using System.Net;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed record SpaceRoute(
    [property: JsonPropertyName("site")] string Site,
    [property: JsonPropertyName("space")] Guid Space);

public static class SpaceRoutes
{
    public static string? Site(string? input)
    {
        if (string.IsNullOrWhiteSpace(input)) return null;
        var text = input.Trim();
        if (text.StartsWith("*.", StringComparison.Ordinal)) text = text[2..];
        if (IPAddress.TryParse(text, out var address) && address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetworkV6)
            return address.ToString();
        if (!text.Contains("://")) text = "https://" + text;
        return Uri.TryCreate(text, UriKind.Absolute, out var link) && link.UserInfo.Length == 0 ? Site(link) : null;
    }

    public static string? Site(Uri link)
    {
        if (!link.IsAbsoluteUri || link.Scheme is not ("http" or "https")) return null;
        var host = link.IdnHost.ToLowerInvariant().Trim('[', ']');
        if (host.EndsWith('.')) host = host[..^1];
        if (host.StartsWith("www.", StringComparison.Ordinal) && host[4..].Contains('.')) host = host[4..];
        if (host.Length is 0 or > 253 || host.Any(c => !char.IsLetterOrDigit(c) && c is not ('.' or ':' or '-'))) return null;
        if (host.Contains(':')) return host;
        return !host.StartsWith('.') && !host.EndsWith('.') && !host.Contains("..") &&
               (host.Contains('.') || host == "localhost") ? host : null;
    }

    public static SpaceRoute? Match(Uri url, IEnumerable<SpaceRoute> routes)
    {
        if (Site(url) is not { } host) return null;
        var ip = IPAddress.TryParse(host, out _);
        return routes.Where(route => !string.IsNullOrEmpty(route.Site) && (host == route.Site ||
            !ip && host.EndsWith("." + route.Site, StringComparison.Ordinal))).MaxBy(route => route.Site.Length);
    }

    public static Workspace? Destination(Uri url, Preferences prefs, IEnumerable<Workspace> spaces, bool outside)
    {
        if (!prefs.UsesSpaces || !prefs.SendsLinksToSpaces || Site(url) == null) return null;
        var list = spaces.ToArray();
        if (Match(url, prefs.SpaceRoutes) is { } route && list.FirstOrDefault(space => space.Id == route.Space) is { } found)
            return found;
        return outside ? list.FirstOrDefault(space => space.Id == prefs.SpaceForOtherLinks) : null;
    }

    public static bool Set(Preferences prefs, string input, Guid destination)
    {
        if (Site(input) is not { } site || destination == Guid.Empty) return false;
        var rule = new SpaceRoute(site, destination);
        var index = prefs.SpaceRoutes.FindIndex(item => item.Site == site);
        if (index >= 0) prefs.SpaceRoutes[index] = rule;
        else prefs.SpaceRoutes.Add(rule);
        return true;
    }

    public static void Migrate(Preferences prefs, IEnumerable<Workspace> spaces)
    {
        // Earlier Windows builds kept external link rules on a window's session.
        foreach (var space in spaces)
        {
            foreach (var entry in space.LandHere)
            {
                if (Site(entry) is not { } site || prefs.SpaceRoutes.Any(rule => rule.Site == site)) continue;
                Set(prefs, site, space.Id);
                prefs.UsesSpaces = prefs.SendsLinksToSpaces = true;
            }
            space.LandHere.Clear();
        }
    }
}
