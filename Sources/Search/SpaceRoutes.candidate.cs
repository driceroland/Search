// Generated from Sources/Search/SpaceRoutes.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SpaceRoute
{
    public string site;

    public Guid space;

    public string id
    {
        get
        {
            return site;
        }
    }

    public SpaceRoute(string site, Guid space)
    {
        this.site = site;
        this.space = space;
    }
}

internal static class SpaceRoutes
{
    public static readonly string key = "spaces.links";

    public static readonly string rulesKey = "spaces.links.rules";

    public static readonly string otherKey = "spaces.links.other";

    private static string? clean(string host)
    {
        var host = host.trimmingCharacters(@in: new CharacterSet(charactersIn: "[]"));
        if (host.hasSuffix("."))
        {
            host.removeLast();
        }
        if (host.hasPrefix("www.") && host.dropFirst(4).contains("."))
        {
            host.removeFirst(4);
        }
        if (!((!host.isEmpty) && (host.count <= 253) && host.allSatisfy((__swiftArg2_0) => ((((__swiftArg2_0.isLetter || __swiftArg2_0.isNumber) || (__swiftArg2_0 == "-")) || (__swiftArg2_0 == ".")) || (__swiftArg2_0 == ":")))))
        {
            return null;
        }
        if (host.contains(":"))
        {
            return host;
        }
        if (!(host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy((__swiftArg3_0) => (!__swiftArg3_0.isEmpty)) && (host.contains(".") || (host == "localhost"))))
        {
            return null;
        }
        return host;
    }

    public static Space? space(Uri @for)
    {
        var prefs = Shared.prefs;
        return space(@for: @for, routes: prefs.spaceRoutes, on: (prefs.usesSpaces && prefs.sendsLinksToSpaces), spaces: Spaces.known);
    }

    public static Space? space(Uri forOutside, List<SpaceRoute> routes, Guid? other, bool on, Dictionary<Guid, Space> spaces)
    {
        if (!(on && (site(of: forOutside) != null)))
        {
            return null;
        }
        return (space(@for: forOutside, routes: routes, on: on, spaces: spaces) ?? other.flatMap)((__swiftArg6_0) => spaces[__swiftArg6_0]);
    }

    public static Space? space(Uri forOutside)
    {
        var prefs = Shared.prefs;
        return space(forOutside: forOutside, routes: prefs.spaceRoutes, other: prefs.spaceForOtherLinks, on: (prefs.usesSpaces && prefs.sendsLinksToSpaces), spaces: Spaces.known);
    }

    public static void remove(string site)
    {
        Shared.prefs.spaceRoutes.removeAll((__swiftArg8_0) => (__swiftArg8_0.site == site));
    }

    public static List<(Guid id, string name)> choices
    {
        get
        {
            var profiles = Profiles.shared;
            return Spaces.read().map((space) => (space.id, (profiles.several ? $"{(profiles.profile(space.profileID).name)} › {(space.name)}" : space.name)));
        }
    }
}

internal struct SpaceRouteList : View
{
    public SpaceRouteList() { }

    public Preferences prefs;

    private string typed = "";

    private Guid? chosen;
}
