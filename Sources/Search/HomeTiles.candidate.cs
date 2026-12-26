// Generated from Sources/Search/HomeTiles.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class TileAddress
{
    public static readonly long most = 2048;

    public static string editable(Uri url)
    {
        return Address.editable(url);
    }
}

internal static class TileName
{
    public static readonly long most = 60;
}

internal struct HomeTiles : View
{
    public static readonly long most = 12;

    public static readonly double chipHeight = 28;

    public static readonly double gap = 6;

    public static readonly double padding = 10;

    public static readonly double iconSize = 14;

    public static readonly double iconGap = 6;

    public static readonly double labelWidth = 140;

    public static readonly double fontSize = 12;

    public readonly Browser browser;

    private FieldState typing;

    private Preferences prefs;

    public bool floating = false;

    public double? floatingWidth;

    public Editing? editorForTest;

    private Editing? editing;

    private string name = "";

    private string address = "";

    private string? problem;

    private Bookmark.ID? hovered;

    private bool addHovered = false;

    private List<Bookmark.ID>? order;

    private Bookmark.ID? dragged;

    private Focus? focus;

    public HomeTiles(Browser browser, bool floating = false, double? floatingWidth = null, Editing? editorForTest = null)
    {
        this.browser = browser;
        typing = browser.typing;
        prefs = browser.prefs;
        this.floating = floating;
        this.floatingWidth = floatingWidth;
        this.editorForTest = editorForTest;
    }

    public static string label(Bookmark tile)
    {
        return (tile.unnamed ? (tile.address.map(TileAddress.shown) ?? "") : tile.title);
    }

    public static bool showing(Browser browser)
    {
        if (!(browser.prefs.homeTiles && browser.typing.typed.isEmpty && (!browser.editingInline)))
        {
            return false;
        }
        return ((browser.active?.isBlank == true) || ((browser.launching && browser.editing)));
    }

    public static long count(Browser browser)
    {
        if (!(browser.prefs.homeTiles))
        {
            return 0;
        }
        var tiles = browser.bookmarks.tiles.count;
        return (tiles + (((browser.tilesEditable && (tiles < most)) ? 1 : 0)));
    }

    public static double height(Browser browser, double width = Metrics.fieldWidth)
    {
        if (!(showing(browser) && (count(browser) > 0)))
        {
            return 0;
        }
        var lines = checked((double)(lines(widths(browser), @in: width)));
        return ((lines * chipHeight) + (((lines - 1)) * gap));
    }

    private List<Bookmark> shownTiles
    {
        get
        {
            var tiles = browser.bookmarks.tiles;
            if (!((order is { } __swiftOptional8)))
            {
                return tiles;
            }
            var byID = new Dictionary(uniqueKeysWithValues: tiles.map((__swiftArg9_0) => (__swiftArg9_0.id, __swiftArg9_0)));
            var held = __swiftOptional8.compactMap((__swiftArg10_0) => byID[__swiftArg10_0]);
            return ((held.count == tiles.count) ? held : tiles);
        }
    }

    private void leaveChips(bool toSuggestions)
    {
        focus = null;
        browser.picked = (((toSuggestions && (!browser.offers.isEmpty))) ? (browser.offers.count - 1) : null);
        browser.giveFieldTheKeys();
    }
}

internal record struct ChipFlow(double gap) : Layout
{
    private double lineWidth(List<long> line, List<CGSize> sizes)
    {
        double sum = 0;
        foreach (var i in line)
        {
            sum += sizes[i].width;
        }
        return (sum + (gap * CGFloat))(Math.Max(0, (line.count - 1)));
    }
}

private record struct TileActions(bool on, Action edit, Action earlier, Action later, Action remove) : ViewModifier
{
    public bool on { get; init; } = on;
    public Action edit { get; init; } = edit;
    public Action earlier { get; init; } = earlier;
    public Action later { get; init; } = later;
    public Action remove { get; init; } = remove;
}

private record struct TileDragging(bool on, Bookmark.ID id, Func<List<Bookmark>> tiles, Action<Bookmark.ID, long> put) : ViewModifier
{
    public bool on { get; init; } = on;
    public Bookmark.ID id { get; init; } = id;
    public Func<List<Bookmark>> tiles { get; init; } = tiles;
    public Action<Bookmark.ID, long> put { get; init; } = put;
    public Bookmark.ID? dragged;

    public List<Bookmark.ID>? order;

    public record struct Drop(Bookmark.ID id, Action<Bookmark.ID, long> put) : DropDelegate
    {
        public Bookmark.ID id { get; init; } = id;
        public Action<Bookmark.ID, long> put { get; init; } = put;
        public Bookmark.ID? dragged;

        public List<Bookmark.ID>? order;

        public bool validateDrop(DropInfo info)
        {
            return (dragged != null);
        }
    }
}
