// Generated from Sources/Search/Pins.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct PinDef(Guid id, string letter, string home, string title, string? name = null, bool? listed = null, Guid? folder = null, Guid? pair = null, bool? titled = null, PairShape? shape = null);

internal record struct PairShape(TabSplit.Axis axis, List<long> lanes, List<double> sizes, List<double> across);

internal static class Pins
{
    public static Dictionary<Guid, List<PinDef>> bySpace = new Dictionary<Guid, List<PinDef>> {  };

    private static Dictionary<Guid, List<PinDef>> sharedBy = new Dictionary<Guid, List<PinDef>> {  };

    private static bool loaded = false;

    private static Uri @file
    {
        get
        {
            return Store.@file("pins.json");
        }
    }

    public static void forgetShared(Guid of)
    {
        load();
        if (!((sharedBy.removeValue(forKey: of) != null)))
        {
            return;
        }
        save();
    }

    public static void forget(Guid space)
    {
        PinFolders.forget(space);
        if (!((bySpace.removeValue(forKey: space) != null)))
        {
            return;
        }
        save();
    }
}
