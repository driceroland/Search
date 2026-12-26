// Generated from Sources/Search/ImportSidebars.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct PinnedTree
{
    public PinnedTree() { }

    private sealed class Box
    {
        public readonly string title;

        public List<Entry> entries = new List<Entry> {  };

        public Box(string title)
        {
            this.title = title;
        }
    }

    private Dictionary<string, Box> boxes = new Dictionary<string, Box> {  };

    private List<Entry> top = new List<Entry> {  };

    public long count = 0;
}

internal static class Ardia
{
    public static Uri folder
    {
        get
        {
            return Chromium.@base.appendingPathComponent("com.ardia.browser", isDirectory: true);
        }
    }
}

internal static class Yab
{
    public static Uri folder
    {
        get
        {
            return Chromium.@base.appendingPathComponent("Yab", isDirectory: true);
        }
    }

    public static readonly string firstID = "00000000-0000-0000-0000-000000000001";

    public static readonly string sharedID = "00000000-0000-0000-0000-000000000A11";

    private static bool isTile(Dictionary<string, Any> entry)
    {
        return (ImportSidebars.text(entry["pin"]) != null);
    }
}

internal static class DiaTabs
{
    public static readonly long page = 4096;

    public static readonly long reserve = 80;
}
