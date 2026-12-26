// Generated from Sources/Search/BookmarksBar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public bool bookmarksBarForTab
    {
        get
        {
            if (!(prefs.bookmarksBar))
            {
                return false;
            }
            if (folded && (!prefs.toolbar))
            {
                return ((prefs.sidebar && prefs.bookmarksNewTabOnly) && (active?.isBlank == true));
            }
            return ((!prefs.bookmarksNewTabOnly) || ((active?.isBlank ?? true)));
        }
    }
}

internal record struct BookmarksBar(Bookmarks bookmarks) : View
{
    public Bookmarks bookmarks { get; init; } = bookmarks;
    public Browser browser;

    public static readonly double height = 30;

    public static readonly double gap = 2;

    public static readonly double air = 10;

    public static readonly double more = (22 + 4);

    private Dictionary<Bookmark.ID, double> widths = new Dictionary<Bookmark.ID, double> {  };

    private double room = 0;

    public record struct More(Action act) : View
    {
        public Action act { get; init; } = act;
        private bool hovering = false;
    }

    public record struct Item(Bookmark node, bool iconsOnly, Action act) : View
    {
        public Bookmark node { get; init; } = node;
        public Action act { get; init; } = act;
        private bool hovering = false;

        public static bool bare(Bookmark node, bool iconsOnly)
        {
            return (node.unnamed || ((iconsOnly && (!node.isFolder))));
        }

        public static string tip(Bookmark node, bool iconsOnly)
        {
            return ((iconsOnly && (!node.isFolder)) ? node.label : ((node.url ?? node.title)));
        }
    }
}

internal record struct BookmarkActions(Browser browser, Bookmarks bookmarks, Bookmark node) : View
{
    public Browser browser { get; init; } = browser;
    public Bookmarks bookmarks { get; init; } = bookmarks;
    public Bookmark node { get; init; } = node;
    public static bool inFolder(Bookmark node, List<Bookmark> roots)
    {
        return (!roots.contains)((__swiftArg1_0) => (__swiftArg1_0.id == node.id));
    }
}

internal record struct SideBookmarks(Browser browser, Bookmarks bookmarks, bool compact = false, bool names = false, double room = 0, bool lined = true) : View
{
    public Browser browser { get; init; } = browser;
    public Bookmarks bookmarks { get; init; } = bookmarks;
    public Preferences prefs;

    private static readonly double gap = 2;

    private static readonly double line = (1 + (2 * 6));

    public static double height(long count, double row, bool lined = true)
    {
        return ((count == 0) ? 0 : ((((checked((double)(count)) * row) + CGFloat)((count - 1)) * gap) + ((lined ? line : 0))));
    }

    public record struct Line(List<Bookmark> nodes, long depth = 0);

    public static readonly double indent = 14;

    public static readonly double treeGutter = 16;

    public static HashSet<Bookmark.ID>? open(Bookmarks bookmarks, bool compact)
    {
        return (compact ? null : bookmarks.sideOpen);
    }

    public static bool tiles(Preferences prefs, bool compact)
    {
        return (prefs.bookmarksIconsOnly && (!compact));
    }

    private record struct Row(Browser browser, Bookmarks bookmarks, Bookmark node, bool compact, bool tile = false, bool tree = false, bool isOpen = false, bool named = false) : View
    {
        public Browser browser { get; init; } = browser;
        public Bookmarks bookmarks { get; init; } = bookmarks;
        public Bookmark node { get; init; } = node;
        public bool compact { get; init; } = compact;
        public Preferences prefs;

        private bool hovering = false;

        private string title
        {
            get
            {
                return (node.unnamed ? ((node.host ?? node.title)) : node.title);
            }
        }
    }
}
