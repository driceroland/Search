// Generated from Sources/Search/Bookmarks.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Bookmark(string title, string? url = null, List<Bookmark>? children = null)
{
    public bool isFolder
    {
        get
        {
            return (url == null);
        }
    }

    public string label
    {
        get
        {
            if (!(unnamed))
            {
                return title;
            }
            return (url.flatMap((__swiftArg1_0) => new URL(@string: __swiftArg1_0)).map(Address.pretty) ?? (url ?? ""));
        }
    }

    public string? host
    {
        get
        {
            return url.flatMap((__swiftArg2_0) => new URL(@string: __swiftArg2_0)?.host()?.lowercased());
        }
    }

    public Uri? address
    {
        get
        {
            return url.flatMap((__swiftArg3_0) => new URL(@string: __swiftArg3_0));
        }
    }

    public static Bookmark site(string title, Uri url)
    {
        return new Bookmark(title: (title.isEmpty ? Address.pretty(url) : title), url: url.absoluteString, children: null);
    }

    public static Bookmark folder(string title, List<Bookmark> children)
    {
        return new Bookmark(title: title, url: null, children: children);
    }
}

internal sealed class Bookmarks
{
    public List<Bookmark> roots = new List<Bookmark> {  };

    private long revision = 0;

    private HashSet<string>? preparedKept;

    private readonly string fileName;

    private bool retired = false;

    private string sideOpenKey
    {
        get
        {
            return ("bookmarks.sideOpen." + fileName);
        }
    }

    public void retire()
    {
        retired = true;
        Disk.remove(@file);
        Backups.forgetBookmarks(of: fileName);
        Store.settings.removeObject(forKey: sideOpenKey);
    }

    public bool isEmpty
    {
        get
        {
            return roots.isEmpty;
        }
    }

    public long count
    {
        get
        {
            return Bookmarks.count(roots);
        }
    }

    private record struct Site(string name, string title, string address, Uri url, string findable)
    {
        public string name { get; init; } = name;
        public string title { get; init; } = title;
        public string address { get; init; } = address;
        public Uri url { get; init; } = url;
        public string findable { get; init; } = findable;
    }

    private List<Site>? sites;

    public Bookmark.ID? parent(Bookmark.ID of)
    {
        return path(to: of)?.last?.id;
    }

    public Bookmark? bookmark(Uri @for)
    {
        return first((__swiftArg4_0) => (__swiftArg4_0.url == @for.absoluteString));
    }

    public Bookmark? bookmark(Bookmark.ID id)
    {
        return first((__swiftArg5_0) => (__swiftArg5_0.id == id));
    }

    private string lastFolderKey
    {
        get
        {
            return ("bookmarks.lastFolder." + fileName);
        }
    }

    public void @file(Bookmark.ID id, Bookmark.ID? into)
    {
        move(id, into: into);
        lastFolder = into;
    }

    public Bookmark? add(Uri url, string title)
    {
        if (!((!contains)(url)))
        {
            return null;
        }
        var made = Bookmark.site(title, url);
        roots.append(made);
        save();
        return made;
    }

    public bool contains(Uri url)
    {
        return kept.contains(url.absoluteString);
    }

    public void remove(Bookmark.ID id)
    {
        roots = Bookmarks.prune(id, from: roots);
        save();
    }

    public (long added, long already) take(List<Bookmark> nodes, string from)
    {
        var taken = takeNoting(nodes, from: from);
        return (taken.added, taken.already);
    }

    private static readonly string topKey = "bookmarks.top";

    private Uri @file
    {
        get
        {
            return Store.@file(fileName);
        }
    }

    public void askRename(Bookmark node)
    {
        if (node.isFolder)
        {
            Ask.name("Rename Folder", placeholder: node.title, initial: node.title, confirm: "Rename", (__swiftArg17_0) => this.update(node.id, title: __swiftArg17_0, url: null));
        }
        else
        {
            Ask.name("Rename Bookmark", detail: "Without a name, the bookmarks bar shows its icon alone.", placeholder: node.label, initial: node.title, confirm: "Rename", empty: true, (__swiftArg18_0) => this.update(node.id, title: __swiftArg18_0, url: null));
        }
    }

    public void adopt(List<Bookmark> nodes)
    {
        if (!((nodes != roots)))
        {
            return;
        }
        roots = nodes;
        save();
    }
}

internal record struct BookmarkOutline(Bookmarks bookmarks, Bookmark.ID? shown, Browser? browser, bool editable, bool commandClickInNewTab, Action<Uri> open, Action<Uri> openInNewTab) : View
{
    public Bookmarks bookmarks { get; init; } = bookmarks;
    public Action<Uri> open { get; init; } = open;
    public Action<Uri> openInNewTab { get; init; } = openInNewTab;
    public HashSet<Bookmark.ID> expanded;

    private Bookmark.ID? dragging;

    private Bookmark.ID? editing;

    private Aim? aimed;

    private DispatchWorkItem? spring;

    public record struct Shown(Bookmark node, long depth, Bookmark.ID? parent, long index, bool isOpen, bool empty = false)
    {
        public Bookmark node { get; init; } = node;
        public long depth { get; init; } = depth;
        public Bookmark.ID? parent { get; init; } = parent;
        public long index { get; init; } = index;
        public bool isOpen { get; init; } = isOpen;
        public string id
        {
            get
            {
                return (empty ? ("empty " + node.id.uuidString) : node.id.uuidString);
            }
        }
    }

    private void toggle(Bookmark.ID id)
    {
        if (expanded.contains(id))
        {
            expanded.remove(id);
        }
        else
        {
            expanded.insert(id);
        }
    }

    private double indent(long depth)
    {
        return (checked((double)(depth)) * 18);
    }

    public enum Zone
    {
        before,
        into,
        after,
    }

    public record struct Aim(Bookmark.ID? id, Zone zone)
    {
        public Bookmark.ID? id { get; init; } = id;
        public Zone zone { get; init; } = zone;
    }

    private record struct Line(long depth) : View
    {
        public long depth { get; init; } = depth;
    }

    private record struct Landing(bool isFolder, Func<bool> allowed, Action<Zone?> aim, Func<Zone, List<NSItemProvider>, bool> land) : ViewModifier
    {
        public bool isFolder { get; init; } = isFolder;
        public Func<bool> allowed { get; init; } = allowed;
        public Action<Zone?> aim { get; init; } = aim;
        public Func<Zone, List<NSItemProvider>, bool> land { get; init; } = land;
        private double height = 1;

        private record struct Spot(Landing landing) : DropDelegate
        {
            public Landing landing { get; init; } = landing;
            public void dropExited(DropInfo info)
            {
                landing.aim(null);
            }
        }
    }

    private record struct Row(Bookmark node, long depth, bool arrows, Action? open, bool isOpen, Action? edit, bool editing, Action doneEditing, Action<string?, string?> save, bool dragging, Zone? aim, bool shown, Action? toggle, Func<List<(Bookmark node, long depth)>> moveTargets, Action<Bookmark.ID?> moveTo, Action rename, Action? newFolder, Action remove, BookmarkActions? actions) : View
    {
        public Bookmark node { get; init; } = node;
        public long depth { get; init; } = depth;
        public bool arrows { get; init; } = arrows;
        public Action? open { get; init; } = open;
        public bool isOpen { get; init; } = isOpen;
        public Action? edit { get; init; } = edit;
        public bool editing { get; init; } = editing;
        public Action doneEditing { get; init; } = doneEditing;
        public Action<string?, string?> save { get; init; } = save;
        public bool dragging { get; init; } = dragging;
        public Zone? aim { get; init; } = aim;
        public bool shown { get; init; } = shown;
        public Action? toggle { get; init; } = toggle;
        public Func<List<(Bookmark node, long depth)>> moveTargets { get; init; } = moveTargets;
        public Action<Bookmark.ID?> moveTo { get; init; } = moveTo;
        public Action rename { get; init; } = rename;
        public Action? newFolder { get; init; } = newFolder;
        public Action remove { get; init; } = remove;
        public BookmarkActions? actions { get; init; } = actions;
        private bool hovering = false;

        private string name = "";

        private string address = "";

        private Field? field;

        public enum Field
        {
            name,
            address,
        }

        private string startTitle = "";

        private string? startURL;

        private double nameWidth = 0;

        private double nameInset
        {
            get
            {
                return ((((node.isFolder || arrows) ? 18 : 0)) + 23);
            }
        }

        private void cancel()
        {
            name = startTitle;
            address = (startURL ?? "");
            if (((node.title != startTitle) || (node.url != startURL)))
            {
                save(startTitle, startURL);
            }
            field = null;
            doneEditing();
        }
    }
}

internal record struct BookmarkDoor(Edge arrowEdge) : View
{
    public Edge arrowEdge { get; init; } = arrowEdge;
    public Browser browser;

    private static View door(Browser browser, bool kept)
    {
        return new Door(icon: (kept ? "bookmark.fill" : "bookmark"), help: "Bookmarks", alternate: () => browser.openBookmarksTab(), () => browser.toggleBookmarks());
    }

    private record struct Kept(Browser browser, Bookmarks bookmarks) : View
    {
        public Browser browser { get; init; } = browser;
        public Bookmarks bookmarks { get; init; } = bookmarks;
        public Tab tab;

        public View body
        {
            get
            {
                return BookmarkDoor.door(browser, kept: (tab.address.map(bookmarks.contains) ?? false));
            }
        }
    }
}

internal record struct BookmarkCard(Bookmarks bookmarks, Bookmark.ID id) : View
{
    public Bookmarks bookmarks { get; init; } = bookmarks;
    public Bookmark.ID id { get; init; } = id;
    public Browser browser;

    private string title = "";

    private bool naming;

    private void @file(Bookmark.ID? into)
    {
        bookmarks.@file(id, into: into);
    }

    private void rename(string typed)
    {
        BookmarkCard.rename(id, typed, @in: bookmarks);
    }

    private void close()
    {
        browser.bookmarksOpen = false;
    }
}

internal struct BookmarksDropdown : View
{
    public Browser browser;

    public readonly Bookmarks bookmarks;

    private HashSet<Bookmark.ID> expanded;

    public BookmarksDropdown(Browser browser, Bookmarks bookmarks)
    {
        this.browser = browser;
        this.bookmarks = bookmarks;
        _expanded = new State(initialValue: Self.opening(bookmarks.roots));
    }

    public double listHeight
    {
        get
        {
            return Self.listHeight(bookmarks.roots, open: expanded);
        }
    }

    private static readonly double line = 28;

    private struct Foot : View
    {
        public readonly string? symbol;

        public readonly string title;

        public readonly Action act;

        private bool hovering = false;

        public Foot(string? symbol, string title, Action act)
        {
            this.symbol = symbol;
            this.title = title;
            this.act = act;
        }
    }
}

internal record struct BookmarksPanel(Bookmarks bookmarks) : View
{
    public Bookmarks bookmarks { get; init; } = bookmarks;
    public Browser browser;

    private string query = "";

    private bool hunting;

    private Bookmark.ID? shown;

    private record struct Found(Bookmark node, List<string> path, Action? open, Action show) : View
    {
        public Bookmark node { get; init; } = node;
        public List<string> path { get; init; } = path;
        public Action? open { get; init; } = open;
        public Action show { get; init; } = show;
        private bool hovering = false;
    }
}

internal sealed class BookmarkMenu : NSObject, NSMenuDelegate
{
    private List<Any> watch = new List<Any> {  };

    private CFRunLoopObserver? looking;

    private bool tracking = false;

    private Dictionary<ObjectIdentifier, List<Bookmark>> folders = new Dictionary<ObjectIdentifier, List<Bookmark>> {  };

    private static readonly long mark = 0x5EAC;

    private static readonly long foot = 0x5EAD;

    private void look()
    {
        if (!((menu is { } __swiftOptional39)))
        {
            return;
        }
        wrap(__swiftOptional39);
        if (tracking && (!__swiftOptional39.items.contains)(where: (__swiftArg40_0) => (__swiftArg40_0.tag == Self.mark)))
        {
            fill(__swiftOptional39);
        }
    }

    private NSMenu? menu
    {
        get
        {
            return NSApp.mainMenu?.items.first(where: (__swiftArg41_0) => (__swiftArg41_0.title == "Bookmarks"))?.submenu;
        }
    }

    private Browser? shown
    {
        get
        {
            return (Browsers.front.flatMap((__swiftArg42_0) => ((!__swiftArg42_0.isPopup) ? __swiftArg42_0 : null)) ?? browser);
        }
    }

    public void swiftUIUpdate()
    {
        if (!((menu is { } __swiftOptional44)))
        {
            return;
        }
        relay.inner?.menuNeedsUpdate(__swiftOptional44);
    }

    public long count
    {
        get
        {
            return (menu?.items.filter((__swiftArg45_0) => (__swiftArg45_0.tag == Self.mark)).count ?? 0);
        }
    }

    public void popUp(List<Bookmark> nodes, string title)
    {
        overflow(nodes, title: title).popUp(positioning: null, at: NSEvent.mouseLocation, @in: null);
    }

    public NSMenu overflow(List<Bookmark> nodes, string title)
    {
        var menu = new NSMenu(title: title);
        foreach (var item in items(@for: nodes))
        {
            menu.addItem(item);
        }
        return menu;
    }

    private sealed class Relay : NSObject, NSMenuDelegate
    {
        public Action<NSMenu>? after;

        public void menuNeedsUpdate(NSMenu menu)
        {
            inner?.menuNeedsUpdate(menu);
            MainActor.assumeIsolated(() => after(menu));
        }

        public void menu(NSMenu menu, NSMenuItem? willHighlight)
        {
            if (!((willHighlight?.tag != BookmarkMenu.mark)))
            {
                return;
            }
            inner?.menu(menu, willHighlight: willHighlight);
        }
    }
}
