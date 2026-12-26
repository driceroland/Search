// Generated from Sources/Search/Loot.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Keep(string name, string from, string path, DateTimeOffset date, string? address = null)
{
    public string id
    {
        get
        {
            return path;
        }
    }

    public Uri url
    {
        get
        {
            return new URL(fileURLWithPath: path);
        }
    }

    public bool stillThere
    {
        get
        {
            return FileManager.@default.fileExists(atPath: path);
        }
    }
}

internal sealed class Loot : ObservableObject
{
    public List<Keep> kept = new List<Keep> {  };

    private readonly Uri @file;

    public readonly bool persists;

    public Loot(Uri @file, bool persists = true)
    {
        this.@file = @file;
        this.persists = persists;
        if (persists)
        {
            load();
        }
    }

    private static Dictionary<Guid, Loot> made = new Dictionary<Guid, Loot> {  };

    public static bool wasDeleted(Guid profile)
    {
        return gone.contains(profile);
    }

    private static Uri @file(Guid of)
    {
        return Store.@file(((of == Profile.personalID) ? "downloads.json" : $"downloads-{(of.uuidString)}.json"));
    }

    public static void forget(Guid profile)
    {
        gone.insert(profile);
        made.removeValue(forKey: profile);
        Disk.remove(@file(of: profile));
    }

    public void add(Keep keep)
    {
        kept.removeAll((__swiftArg2_0) => (__swiftArg2_0.path == keep.path));
        kept.insert(keep, at: 0);
        if ((kept.count > 50))
        {
            kept.removeLast((kept.count - 50));
        }
        save();
    }

    public void forget(Keep keep)
    {
        kept.removeAll((__swiftArg3_0) => (__swiftArg3_0.id == keep.id));
        save();
    }

    public void forgetAddresses()
    {
        if (!(kept.contains(where: (__swiftArg4_0) => (__swiftArg4_0.address != null))))
        {
            return;
        }
        foreach (var index in kept.indices)
        {
            kept[index].address = null;
        }
        save();
    }

    public void forgetAddresses(DateTimeOffset since)
    {
        if (!(kept.contains(where: (__swiftArg5_0) => ((__swiftArg5_0.address != null) && (__swiftArg5_0.date >= since)))))
        {
            return;
        }
        foreach (var index in kept.indices)
        {
            kept[index].address = null;
        }
        save();
    }

    public void reveal(Keep keep)
    {
        NSWorkspace.shared.activateFileViewerSelecting(new[] { keep.url });
    }

    public void open(Keep keep)
    {
        NSWorkspace.shared.open(keep.url);
    }
}
