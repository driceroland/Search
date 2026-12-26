// Generated from Sources/Search/SyncMerge.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SyncEntry(string? v, double t, string d);

internal record struct SyncFile(long format, string device, string? name, string scope, double written, Dictionary<string, SyncEntry> items);

internal static class SyncMerge
{
    public static readonly long format = 1;

    public static readonly double tombstoneLife = (((365 * 24) * 60) * 60);

    public static readonly long wholeKindFloor = 5;

    public static Dictionary<string, SyncEntry> prune(Dictionary<string, SyncEntry> map, double now)
    {
        return map.filter((__swiftArg1_0) => ((__swiftArg1_0.value.v != null) || (__swiftArg1_0.value.t >= (now - tombstoneLife))));
    }
}

internal record struct SyncedSpace(string name, long colour, string? icon = null, bool? sharesSignIns = null);

internal record struct SyncedPin(string letter, string home, string? name = null, bool? listed = null);

internal record struct SyncedPinFolder(string name, Guid? parent = null, Uri? feed = null, long? color = null);

internal record struct SyncedBookmark(string title, string? url = null);

internal static class SyncItems
{
    public static readonly string spacesOrder = "order:spaces";

    public static string spaceKey(Guid id)
    {
        return ("space:" + id.uuidString);
    }

    public static string gradientKey(Guid id)
    {
        return ("gradient:" + id.uuidString);
    }

    public static string strengthKey(Guid id)
    {
        return ("strength:" + id.uuidString);
    }

    public static readonly string sharedSpace = "shared";

    public static string pinKey(string space, Guid id)
    {
        return $"pin:{(space)}:{(id.uuidString)}";
    }

    public static string pinOrder(string space)
    {
        return $"order:pins:{(space)}";
    }

    public static string pinTitle(Guid id)
    {
        return $"title:pin:{(id.uuidString)}";
    }

    public static string inFolderKey(Guid pin)
    {
        return ("infolder:" + pin.uuidString);
    }

    public static string pinFolderKey(Guid space, Guid id)
    {
        return $"pinfolder:{(space.uuidString)}:{(id.uuidString)}";
    }

    public static string pinFoldersOrder(Guid space)
    {
        return ("pinfolders:" + space.uuidString);
    }

    public static readonly string rootFolder = "root";

    public static string bookmarkKey(Guid id)
    {
        return ("bm:" + id.uuidString);
    }

    public static string childrenKey(string folder)
    {
        return ("kids:" + folder);
    }
}
