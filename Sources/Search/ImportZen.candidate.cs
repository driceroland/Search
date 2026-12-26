// Generated from Sources/Search/ImportZen.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Zen
{
    public static List<Uri> folders(Mozilla.Source of, string? profile)
    {
        return of.files(only: profile).map((__swiftArg2_0) => __swiftArg2_0.deletingLastPathComponent().resolvingSymlinksInPath());
    }

    public static (long spaces, long pinned)? counts(Mozilla.Source @in, string? profile)
    {
        return sidebar(@in: @in, profile: profile).map((__swiftArg4_0) => (__swiftArg4_0.spaces.count, (__swiftArg4_0.pinnedCount + __swiftArg4_0.favorites.count)));
    }

    private record struct Folder(string? name = null, string? parent = null, bool split = false, bool live = false);

    private record struct Tree(Dictionary<string, List<Entry>> roots, Dictionary<string, List<Entry>> children, Dictionary<string, string> names, long count = 0)
    {
    }

    public static string hex((double r, double g, double b) c)
    {
        return new String(format: "#%02X%02X%02X", checked((long)(((c.r * 255)).rounded())), checked((long)(((c.g * 255)).rounded())), checked((long)(((c.b * 255)).rounded())));
    }
}
