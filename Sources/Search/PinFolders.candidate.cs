// Generated from Sources/Search/PinFolders.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct PinFolder(Guid id, string name, Guid? parent = null, bool collapsed = false, Uri? feed = null, List<FeedItem>? items = null, long? color = null)
{
    public bool isLive
    {
        get
        {
            return (feed != null);
        }
    }
}

internal record struct FeedItem(Guid id, string title, Uri link);

internal static class PinTree
{
    public static readonly long maxDepth = 5;

    public static long depth(Guid of, List<PinFolder> @in)
    {
        return (ancestors(of: of, @in: @in).count + 1);
    }

    public static bool canMove(Guid id, Guid? into, List<PinFolder> @in)
    {
        if (!((into is { } __swiftOptional3)))
        {
            return true;
        }
        if (isLive(__swiftOptional3, @in: @in))
        {
            return false;
        }
        if (((__swiftOptional3 == id) || ancestors(of: __swiftOptional3, @in: @in).contains(id)))
        {
            return false;
        }
        return ((depth(of: __swiftOptional3, @in: @in) + height)(of: id, @in: @in) <= maxDepth);
    }

    public static bool canMake(Guid? @in, List<PinFolder> @in)
    {
        if (!((@in is { } __swiftOptional4)))
        {
            return true;
        }
        return ((@in.contains((__swiftArg5_0) => (__swiftArg5_0.id == __swiftOptional4)) && (!isLive)(__swiftOptional4, @in: @in)) && (depth(of: __swiftOptional4, @in: @in) < maxDepth));
    }

    public static bool isLive(Guid? id, List<PinFolder> @in)
    {
        if (!((id is { } __swiftOptional6)))
        {
            return false;
        }
        return @in.contains((__swiftArg7_0) => ((__swiftArg7_0.id == __swiftOptional6) && __swiftArg7_0.isLive));
    }

    public static (List<PinFolder> left, List<PinFolder> there) carrying(Guid id, List<PinFolder> from, List<PinFolder> onto)
    {
        var carried = subtree(id, @in: from);
        if (!((!carried.isEmpty)))
        {
            return (from, onto);
        }
        var moved = from.filter((__swiftArg10_0) => carried.contains(__swiftArg10_0.id)).map((folder) => { var folder = folder; if ((folder.id == id)) {     folder.parent = null; } return folder; });
        return (from.filter((__swiftArg11_0) => (!carried.contains)(__swiftArg11_0.id)), (onto.filter((__swiftArg12_0) => (!carried.contains)(__swiftArg12_0.id)) + moved));
    }

    public record struct Place(Guid? folder = null, Guid? anchor = null, bool after = false);

    public record struct FolderPlace(Guid? parent = null, Guid? before = null);
}

internal static class PinFolders
{
    public static Dictionary<Guid, List<PinFolder>> bySpace = new Dictionary<Guid, List<PinFolder>> {  };

    private static bool loaded = false;

    private static Uri @file
    {
        get
        {
            return Store.@file("pin-folders.json");
        }
    }

    public static void load()
    {
        if (!((!loaded)))
        {
            return;
        }
        loaded = true;
        bySpace = read(@file);
    }

    public static void forget(Guid space)
    {
        load();
        if (!((bySpace.removeValue(forKey: space) != null)))
        {
            return;
        }
        save();
    }

    private static void save()
    {
        var all = bySpace;
        Disk.write(@file, () => encode(all));
    }
}
