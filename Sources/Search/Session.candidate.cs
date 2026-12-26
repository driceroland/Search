// Generated from Sources/Search/Session.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Session
{
    public record struct Entry(string url, string title, string? pin = null, string? name = null, string? home = null, Guid? groupID = null, Guid? pinID = null, DateTimeOffset? touched = null, DateTimeOffset? letGo = null, bool? listed = null, bool muted = false, Browser.Keepsake? keepsake = null, Guid? twinID = null, Guid? lifted = null, bool? unseen = null)
    {
        public enum CodingKeys
        {
            url,
            title,
            pin,
            name,
            home,
            groupID,
            pinID,
            touched,
            letGo,
            listed,
            muted,
            twinID,
            lifted,
            unseen,
        }

        public static class CodingKeysRawValues
        {
            public static string RawValue(CodingKeys value) => value switch
            {
                CodingKeys.url => "url",
                CodingKeys.title => "title",
                CodingKeys.pin => "pin",
                CodingKeys.name => "name",
                CodingKeys.home => "home",
                CodingKeys.groupID => "groupID",
                CodingKeys.pinID => "pinID",
                CodingKeys.touched => "touched",
                CodingKeys.letGo => "letGo",
                CodingKeys.listed => "listed",
                CodingKeys.muted => "muted",
                CodingKeys.twinID => "twinID",
                CodingKeys.lifted => "lifted",
                CodingKeys.unseen => "unseen",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }
    }

    public record struct Shape(List<Entry> tabs, long active, List<TabGroup>? groups, List<Split> splits);

    public record struct Split(List<long> tabs, TabSplit.Axis axis, List<double> sizes, long? focused = null, List<long>? lanes = null, List<double>? across = null);

    private static Uri @file(Guid space)
    {
        return Store.@file(((space == Space.firstID) ? "session.json" : $"session-{(space.uuidString)}.json"));
    }

    public record struct FreshRow(bool hasUnpinnedTabs, HashSet<Guid> discardedTwins)
    {
        public bool hasUnpinnedTabs { get; init; } = hasUnpinnedTabs;
        public HashSet<Guid> discardedTwins { get; init; } = discardedTwins;
    }

    public static void erase(Guid space, Backups.Going going)
    {
        if (!((space != Space.firstID)))
        {
            return;
        }
        Backups.setAside(@file(space), going);
    }
}
