// Generated from Sources/Search/ImportWebKit.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class WebKitBrowser
{
    public record struct Source(string name, Kind kind, string folder)
    {
        public string name { get; init; } = name;
        public Kind kind { get; init; } = kind;
        public string folder { get; init; } = folder;
        public string id
        {
            get
            {
                return name;
            }
        }

        public List<Uri> profiles(string? only)
        {
            if (!((only is { } __swiftOptional1)))
            {
                return profiles;
            }
            return profiles.filter((__swiftArg2_0) => (__swiftArg2_0.lastPathComponent == __swiftOptional1));
        }
    }

    public static List<Source> installed()
    {
        return known.filter((__swiftArg4_0) => (!__swiftArg4_0.profiles.isEmpty));
    }

    public record struct OrionItem(string id, string? parent, bool folder, string title, string? url, long index);

    public static readonly TimeInterval appleEpoch = 978_307_200;

    public static ImportSource.Preview preview(Source of, string? profile, long limit = 3000)
    {
        return new ImportSource.Preview(bookmarks: Bookmarks.count(bookmarkRead(@in: of, profile: profile).nodes), places: places(@in: of, profile: profile, limit: limit).count);
    }
}
