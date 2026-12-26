using System.Net;
using System.Text;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace Search.Core;

public record Bookmark(string Title, string Url, string Folder = "")
{
    [JsonIgnore] public bool Unnamed => string.IsNullOrWhiteSpace(Title);
    [JsonIgnore] public string Label => Unnamed ? Address.Pretty(Url) : Title;
    [JsonIgnore] public string Host => Uri.TryCreate(Url, UriKind.Absolute, out var address) && address.Host.Length != 0
        ? address.Host : "•";
}

/// <summary>Position in the profile's list of sites. Consecutive empty folders can share a position.</summary>
public sealed record BookmarkFolder(string Path, int Before,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Label = null);

/// <summary>A snapshot for menus, drag targets and the bookmark manager. Site is null for a folder.</summary>
public sealed class BookmarkNode
{
    internal BookmarkNode(string label, string path, Bookmark? site = null) =>
        (Label, Path, Site) = (label, path, site);

    private List<BookmarkNode>? items;
    internal List<BookmarkNode> Items => items ??= [];
    public IReadOnlyList<BookmarkNode> Children => items ?? (IReadOnlyList<BookmarkNode>)Array.Empty<BookmarkNode>();
    public string Label { get; internal set; }
    public string Path { get; internal set; }
    public Bookmark? Site { get; }
    public bool IsFolder => Site == null;
    public bool InFolder => IsFolder ? Path.Contains(" / ", StringComparison.Ordinal) : Path.Length != 0;

    internal static BookmarkNode Page(Bookmark site) => new(site.Label, site.Folder, site);

    public IEnumerable<BookmarkNode> Descendants()
    {
        foreach (var child in Children)
        {
            yield return child;
            if (child.IsFolder)
                foreach (var nested in child.Descendants()) yield return nested;
        }
    }
}

public sealed partial class Library
{
    private const string Separator = " / ";
    private const int FolderDepth = 64;

    // Keep the original profile format for sites. Markers capture the position of each folder,
    // including empty ones, without duplicating sites in the profile or in address suggestions.
    public List<Bookmark> Bookmarks { get; set; } = [];
    public List<BookmarkFolder> BookmarkFolders { get; set; } = [];
    public HashSet<string> ExpandedBookmarkFolders { get; set; } = [];
    public string? BookmarkImportSource { get; set; }

    private string lastBookmarkFolder = "";
    public string LastBookmarkFolder
    {
        get => lastBookmarkFolder.Length == 0 || BookmarkFolders.Any(f => f.Path == lastBookmarkFolder) ||
            Bookmarks.Any(b => Within(b.Folder, lastBookmarkFolder)) ? lastBookmarkFolder : "";
        set => lastBookmarkFolder = value ?? "";
    }

    private static bool Within(string path, string folder) =>
        path == folder || path.StartsWith(folder + Separator, StringComparison.Ordinal);

    private static string JoinFolder(string parent, string name) =>
        parent.Length == 0 ? name : parent + Separator + name;

    private static string ParentFolder(string path)
    {
        var index = path.LastIndexOf(Separator, StringComparison.Ordinal);
        return index >= 0 ? path[..index] : "";
    }

    private static string Leaf(string path)
    {
        var index = path.LastIndexOf(Separator, StringComparison.Ordinal);
        return index >= 0 ? path[(index + Separator.Length)..] : path;
    }

    // A folder's picker path identifies it even when two siblings share a title. The marker
    // stores the original title when it differs, so neither the bar nor exports gain a suffix.
    // Keep an allocated path on sibling reorder or removal to preserve open and last-folder state.
    private sealed class FolderKeys
    {
        private readonly Dictionary<string, int> occupied = new(StringComparer.Ordinal);

        internal FolderKeys(BookmarkNode? parent = null, BookmarkNode? except = null)
        {
            if (parent == null) return;
            foreach (var child in parent.Children)
                if (child.IsFolder && child != except) occupied[child.Path] = 1;
        }

        internal string Claim(string parent, string label)
        {
            var preferred = JoinFolder(parent, label.Contains(Separator) ? label.Replace('/', '∕') : label);
            if (occupied.TryAdd(preferred, 1)) return preferred;
            var number = occupied[preferred];
            string key;
            do { key = $"{preferred} ({++number})"; } while (!occupied.TryAdd(key, 1));
            occupied[preferred] = number;
            return key;
        }
    }

    private static int Depth(string path) => path.Length == 0 ? 0 : path.Split(Separator).Length;
    private static string FolderName(string name) => Address.Clean(name).Trim();

    // Legacy profiles and native browser imports have only site paths. Infer each folder at
    // the first occurrence of one of its links. Explicit positions keep a folder stable even
    // after its last page moves away.
    private BookmarkNode Root()
    {
        var root = new BookmarkNode("", "");
        var folders = new Dictionary<string, BookmarkNode>(StringComparer.Ordinal) { [""] = root };
        BookmarkNode Folder(string path)
        {
            if (folders.TryGetValue(path, out var existing)) return existing;
            var parent = root;
            foreach (var part in path.Split(Separator, FolderDepth, StringSplitOptions.RemoveEmptyEntries))
            {
                var key = JoinFolder(parent.Path, part);
                if (!folders.TryGetValue(key, out var node))
                {
                    node = new BookmarkNode(part, key);
                    folders.Add(key, node);
                    parent.Items.Add(node);
                }
                parent = node;
            }
            return parent;
        }

        int cursor = 0;
        void AppendSites(int before)
        {
            while (cursor < before && cursor < Bookmarks.Count)
            {
                var site = Bookmarks[cursor++];
                Folder(site.Folder).Items.Add(BookmarkNode.Page(site));
            }
        }
        foreach (var marker in BookmarkFolders)
        {
            AppendSites(marker.Before);
            var folder = Folder(marker.Path);
            if (marker.Label is { Length: > 0 }) folder.Label = marker.Label;
        }
        AppendSites(Bookmarks.Count);
        return root;
    }

    private void Keep(IReadOnlyList<BookmarkNode> nodes)
    {
        var markers = new List<BookmarkFolder>();
        var pages = new List<Bookmark>();
        var keys = new FolderKeys();
        void Visit(IReadOnlyList<BookmarkNode> children, string parent)
        {
            foreach (var child in children)
            {
                if (child.Site is { } site) pages.Add(site.Folder == parent ? site : site with { Folder = parent });
                else
                {
                    var path = keys.Claim(parent, Leaf(child.Path));
                    markers.Add(new(path, pages.Count, Leaf(path) == child.Label ? null : child.Label));
                    Visit(child.Children, path);
                }
            }
        }
        Visit(nodes, "");
        Bookmarks = pages;
        BookmarkFolders = markers;
        menuTree = null;
        menuSites = [];
        menuFolders = [];
    }

    // The toolbar is redrawn on navigation. Avoid rebuilding every menu row and recalculating
    // icon-only labels on each redraw. Older callers append and edit the flat lists directly,
    // so comparing only counts would miss edits and reordering.
    private BookmarkNode? menuTree;
    private Bookmark[] menuSites = [];
    private BookmarkFolder[] menuFolders = [];

    private BookmarkNode MenuTree()
    {
        static bool Unchanged<T>(T[] snapshot, List<T> current) where T : class
        {
            if (snapshot.Length != current.Count) return false;
            for (int i = 0; i < snapshot.Length; i++)
                if (!ReferenceEquals(snapshot[i], current[i])) return false;
            return true;
        }
        if (menuTree != null && Unchanged(menuSites, Bookmarks) && Unchanged(menuFolders, BookmarkFolders))
            return menuTree;
        menuSites = Bookmarks.ToArray();
        menuFolders = BookmarkFolders.ToArray();
        return menuTree = Root();
    }

    public IReadOnlyList<BookmarkNode> BookmarkTree() => MenuTree().Children;

    public IReadOnlyList<string> BookmarkFolderPaths() =>
        MenuTree().Descendants().Where(node => node.IsFolder).Select(node => node.Path).ToArray();

    public IEnumerable<(string Path, string Label, int Depth)> BookmarkDestinations(BookmarkNode node)
    {
        var height = node.IsFolder ? node.Descendants().Where(child => child.IsFolder)
            .Select(child => Depth(child.Path) - Depth(node.Path) + 1).DefaultIfEmpty(1).Max() : 0;
        return Visit(BookmarkTree(), 0);

        IEnumerable<(string Path, string Label, int Depth)> Visit(IReadOnlyList<BookmarkNode> nodes, int depth)
        {
            if (depth + 1 + height > FolderDepth) yield break;
            foreach (var target in nodes)
            {
                if (!target.IsFolder || node.IsFolder && target.Path == node.Path) continue;
                if (target.Path != node.Path) yield return (target.Path, target.Label, depth);
                foreach (var child in Visit(target.Children, depth + 1)) yield return child;
            }
        }
    }

    public IEnumerable<BookmarkNode> MatchBookmarks(string text)
    {
        var words = text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (words.Length == 0) return [];
        return MenuTree().Descendants().Where(node => words.All(word =>
            node.Label.Contains(word, StringComparison.OrdinalIgnoreCase) ||
            node.Site?.Url.Contains(word, StringComparison.OrdinalIgnoreCase) == true));
    }

    public IReadOnlyList<Bookmark> HomeBookmarks(int limit = 16) =>
        HomeGrid.Sites(this, limit);

    private static BookmarkNode? FindFolder(BookmarkNode root, string path) =>
        path.Length == 0 ? root : root.Descendants().FirstOrDefault(n => n.IsFolder && n.Path == path);

    public bool ToggleBookmarkFolder(string path)
    {
        if (path.Length == 0 || FindFolder(MenuTree(), path) == null) return false;
        if (ExpandedBookmarkFolders.Add(path)) return true;
        ExpandedBookmarkFolders.Remove(path);
        return false;
    }

    private static BookmarkNode? NewFolder(BookmarkNode parent, string name)
    {
        name = FolderName(name);
        if (name.Length == 0 || Depth(parent.Path) >= FolderDepth) return null;
        var folder = new BookmarkNode(name, new FolderKeys(parent).Claim(parent.Path, name));
        parent.Items.Add(folder);
        return folder;
    }

    public string? AddBookmarkFolder(string name, string parent = "")
    {
        var root = Root();
        if (FindFolder(root, parent) is not { } target || NewFolder(target, name) is not { } folder) return null;
        Keep(root.Children);
        return folder.Path;
    }

    private void UpdateFolderPaths(string oldPath, string? newPath)
    {
        MoveSyncBookmarkFolderIdentity(oldPath, newPath);
        string Change(string path) => newPath == null ? "" : newPath + path[oldPath.Length..];
        if (Within(lastBookmarkFolder, oldPath)) lastBookmarkFolder = Change(lastBookmarkFolder);
        foreach (var path in ExpandedBookmarkFolders.Where(path => Within(path, oldPath)).ToArray())
        {
            ExpandedBookmarkFolders.Remove(path);
            if (newPath != null) ExpandedBookmarkFolders.Add(Change(path));
        }
    }

    public bool RenameBookmarkFolder(string path, string name)
    {
        name = FolderName(name);
        var root = Root();
        if (path.Length == 0 || name.Length == 0 || FindFolder(root, path) is not { } folder ||
            FindFolder(root, ParentFolder(path)) is not { } parent) return false;
        if (name == folder.Label) return true;
        var destination = new FolderKeys(parent, folder).Claim(parent.Path, name);
        folder.Path = destination;
        folder.Label = name;
        UpdateFolderPaths(path, destination);
        Keep(root.Children);
        return true;
    }

    public bool RemoveBookmarkFolder(string path)
    {
        var root = Root();
        if (path.Length == 0 || FindFolder(root, ParentFolder(path)) is not { } parent ||
            parent.Items.RemoveAll(node => node.IsFolder && node.Path == path) == 0) return false;
        UpdateFolderPaths(path, null);
        Keep(root.Children);
        return true;
    }

    public bool MoveBookmarkFolder(string path, string parent, int? index = null)
    {
        var root = Root();
        if (path.Length == 0 || Within(parent, path) || FindFolder(root, path) is not { } folder ||
            FindFolder(root, ParentFolder(path)) is not { } from || FindFolder(root, parent) is not { } to)
            return false;
        var destination = from == to ? path : new FolderKeys(to).Claim(parent, folder.Label);
        var delta = Depth(destination) - Depth(path);
        if (delta > 0 && (Depth(destination) > FolderDepth ||
            folder.Descendants().Any(n => n.IsFolder && Depth(n.Path) + delta > FolderDepth))) return false;
        Transfer(folder, from, to, index);
        folder.Path = destination;
        if (destination != path) UpdateFolderPaths(path, destination);
        Keep(root.Children);
        return true;
    }

    // Drop indices refer to the siblings before removal. A drop immediately below itself stays put.
    private static void Transfer(BookmarkNode node, BookmarkNode from, BookmarkNode to, int? index)
    {
        var old = from.Items.IndexOf(node);
        var slot = index ?? to.Items.Count;
        if (from == to && old < slot) slot--;
        from.Items.RemoveAt(old);
        to.Items.Insert(Math.Clamp(slot, 0, to.Items.Count), node);
    }

    private static string? BookmarkUrl(string text) =>
        Address.TryNavigate(text, out var page) && page.Scheme is "http" or "https" ? page.AbsoluteUri : null;

    /// <summary>Resolve the page a bookmark card represents without changing the selected tab or the library.</summary>
    public Bookmark? BookmarkTarget(Tab? tab, string? typed = null)
    {
        if (typed != null && BookmarkUrl(typed) is { } address)
            return Bookmarks.FirstOrDefault(b => b.Url == address)
                ?? new Bookmark(new Uri(address).Host, address, LastBookmarkFolder);
        if (tab == null || ImportArc.Page(tab.Url) is not { } page) return null;
        return Bookmarks.FirstOrDefault(b => b.Url == page.AbsoluteUri) ??
            new Bookmark(tab.Name ?? tab.Title ?? Address.Pretty(page.AbsoluteUri), page.AbsoluteUri, LastBookmarkFolder);
    }

    public Bookmark? AddBookmark(string title, string url, string? folder = null)
    {
        if (BookmarkUrl(url) is not { } address) return null;
        if (Bookmarks.FirstOrDefault(b => b.Url == address) is { } existing) return existing;
        var root = Root();
        if (FindFolder(root, folder ?? LastBookmarkFolder) is not { } parent) return null;
        title = Address.Clean(title).Trim();
        var site = new Bookmark(title.Length == 0 ? Address.Pretty(address) : title, address, parent.Path);
        parent.Items.Add(BookmarkNode.Page(site));
        Keep(root.Children);
        return site;
    }

    // Exact copies can occur in an all-tabs folder. Operate on the selected row even if it
    // compares equal to a sibling, and ignore stale menu commands for an already removed row.
    private static BookmarkNode? FindSite(BookmarkNode parent, Bookmark site) =>
        parent.Items.FirstOrDefault(n => ReferenceEquals(n.Site, site));

    public bool EditBookmark(Bookmark item, string title, string url, string folder)
    {
        var root = Root();
        if (BookmarkUrl(url) is not { } address || FindFolder(root, item.Folder) is not { } from ||
            FindSite(from, item) is not { } current || FindFolder(root, folder) is not { } to) return false;
        var updated = BookmarkNode.Page(new Bookmark(Address.Clean(title).Trim(), address, folder));
        if (from == to) from.Items[from.Items.IndexOf(current)] = updated;
        else
        {
            from.Items.Remove(current);
            to.Items.Add(updated);
        }
        LastBookmarkFolder = folder;
        MoveSyncBookmarkIdentity(item, updated.Site!);
        Keep(root.Children);
        return true;
    }

    public bool MoveBookmark(Bookmark item, string parent, int? index = null)
    {
        var root = Root();
        if (FindFolder(root, item.Folder) is not { } from || FindSite(from, item) is not { } current ||
            FindFolder(root, parent) is not { } to) return false;
        Transfer(current, from, to, index);
        Keep(root.Children);
        return true;
    }

    public bool RemoveBookmark(Bookmark item)
    {
        var root = Root();
        if (FindFolder(root, item.Folder) is not { } parent || FindSite(parent, item) is not { } node) return false;
        parent.Items.Remove(node);
        Keep(root.Children);
        return true;
    }

    public static IReadOnlyList<Bookmark> BookmarkableTabs(IEnumerable<Tab> tabs)
    {
        var pages = new List<Bookmark>();
        foreach (var tab in tabs)
        {
            if (tab.Private || ImportArc.Page(tab.Url) is not { } address) continue;
            var label = Address.Clean(tab.Name ?? tab.Title ?? "").Trim();
            pages.Add(new(label.Length == 0 ? Address.Pretty(address.AbsoluteUri) : label, address.AbsoluteUri));
        }
        return pages;
    }

    public int BookmarkAllTabs(IEnumerable<Bookmark> pages, string name, string parent = "")
    {
        var root = Root();
        if (FindFolder(root, parent) is not { } target || NewFolder(target, name) is not { } folder) return 0;
        foreach (var page in pages)
            if (ImportArc.Page(page.Url) is { } url)
                folder.Items.Add(BookmarkNode.Page(page with { Folder = folder.Path, Url = url.AbsoluteUri }));
        if (folder.Children.Count != 0) Keep(root.Children);
        return folder.Children.Count;
    }

    public static IEnumerable<Bookmark> ImportBookmarks(string html) =>
        Pages(ParseBookmarksHtml(html));

    private static IEnumerable<Bookmark> Pages(IEnumerable<BookmarkNode> nodes)
    {
        foreach (var node in nodes)
        {
            if (node.Site is { } site) yield return site;
            else foreach (var nested in Pages(node.Children)) yield return nested;
        }
    }

    private const RegexOptions HtmlOptions = RegexOptions.IgnoreCase | RegexOptions.Singleline |
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking;

    [GeneratedRegex(@"<h3\b(?<folder>[^>]*)>(?<name>.*?)</h3\s*>|<a\b(?<site>[^>]*)>(?<name>.*?)</a\s*>|<(?<close>/?)dl\b[^>]*>", HtmlOptions)]
    private static partial Regex BookmarkTokens();

    [GeneratedRegex("""(?:^|\s+)(?<key>[\w:-]+)\s*=\s*(?:"(?<value>[^"]*)"|'(?<value>[^']*)'|(?<value>[^\s>]+))""", HtmlOptions)]
    private static partial Regex BookmarkAttributes();

    [GeneratedRegex(@"<[^>]*>", HtmlOptions)]
    private static partial Regex BookmarkTags();

    private static string? Attribute(string attributes, string key)
    {
        foreach (Match attribute in BookmarkAttributes().Matches(attributes))
            if (attribute.Groups["key"].Value.Equals(key, StringComparison.OrdinalIgnoreCase))
                return WebUtility.HtmlDecode(attribute.Groups["value"].Value);
        return null;
    }

    // Netscape bookmark files usually omit </DT> and </P>, and can end in an open folder.
    // Materialise each list as it opens so a truncated export still yields its readable pages.
    public static IReadOnlyList<BookmarkNode> ParseBookmarksHtml(string html) => ParseBookmarksHtml(html, out _);

    public static IReadOnlyList<BookmarkNode> ParseBookmarksHtml(string html, out int dropped,
        CancellationToken cancellation = default, Action<int, int>? progress = null)
    {
        cancellation.ThrowIfCancellationRequested();
        dropped = 0;
        var root = new BookmarkNode("", "");
        var parent = root;
        var stack = new Stack<BookmarkNode>();
        var keys = new FolderKeys();
        string? pending = null;
        var toolbar = false;
        // MatchCollection retains every match on long files. Advance one tag at a time so
        // cancellation can stop a large parse and previous matches can be collected.
        for (var token = BookmarkTokens().Match(html); token.Success; token = token.NextMatch())
        {
            progress?.Invoke(token.Index + token.Length, html.Length);
            cancellation.ThrowIfCancellationRequested();
            if (token.Groups["name"].Success)
            {
                var title = WebUtility.HtmlDecode(BookmarkTags().Replace(token.Groups["name"].Value, ""))
                    .Replace('\u00a0', ' ').Trim();
                if (token.Groups["folder"].Success)
                {
                    pending = FolderName(title);
                    toolbar = string.Equals(Attribute(token.Groups["folder"].Value, "personal_toolbar_folder"),
                        "true", StringComparison.OrdinalIgnoreCase);
                }
                else if (Attribute(token.Groups["site"].Value, "href") is { } href)
                {
                    if (ImportArc.Page(href) is not { } address) { dropped++; continue; }
                    var site = new Bookmark(Address.Clean(title), address.AbsoluteUri, parent.Path);
                    parent.Items.Add(BookmarkNode.Page(site));
                }
            }
            else if (token.Groups["close"].Length != 0)
            {
                if (stack.TryPop(out var previous)) parent = previous;
            }
            else
            {
                var wrap = (pending != null || stack.Count != 0 || root.Children.Count != 0) &&
                    !(toolbar && stack.Count <= 1) && Depth(parent.Path) < FolderDepth;
                stack.Push(parent);
                if (wrap)
                {
                    var name = string.IsNullOrEmpty(pending) ? "Folder" : pending;
                    var folder = new BookmarkNode(name, keys.Claim(parent.Path, name));
                    parent.Items.Add(folder);
                    parent = folder;
                }
                pending = null;
                toolbar = false;
            }
        }
        progress?.Invoke(html.Length, html.Length);
        cancellation.ThrowIfCancellationRequested();
        return root.Children;
    }

    public int MergeBookmarksHtml(string html, string? source = null) =>
        MergeBookmarks(ParseBookmarksHtml(html), source);

    public int MergeBookmarks(IReadOnlyList<BookmarkNode> incoming, string? source = null)
    {
        if (incoming.Count == 0) return 0;
        var root = Root();
        if (root.Children.Count == 0)
        {
            Keep(incoming);
            BookmarkImportSource = source;
            return Bookmarks.Count;
        }

        // Repeat imports from the browser that originally populated a profile go to the
        // top level. For old profiles without that setting, infer it from URL overlap.
        var destination = root;
        if (!string.IsNullOrWhiteSpace(source))
        {
            if (BookmarkImportSource == null)
            {
                var ours = Bookmarks.Select(site => site.Url).ToHashSet(StringComparer.Ordinal);
                var theirs = Pages(incoming).ToArray();
                if (theirs.Length != 0 && theirs.Count(page => ours.Contains(page.Url)) * 2 >= theirs.Length)
                    BookmarkImportSource = source;
            }
            if (BookmarkImportSource != source)
            {
                var name = FolderName(source);
                destination = FindFolder(root, name) ?? NewFolder(root, name)
                    ?? throw new InvalidDataException("This import needs a valid bookmark folder name.");
            }
        }

        int added = 0;
        void Merge(BookmarkNode target, IReadOnlyList<BookmarkNode> children)
        {
            var known = target.Children.Where(n => n.Site != null).Select(n => n.Site!.Url).ToHashSet(StringComparer.Ordinal);
            // Match repeated names by sibling occurrence so reimporting a pair of same-name
            // folders neither copies them twice nor combines their children.
            var folders = target.Children.Where(n => n.IsFolder).GroupBy(n => n.Label, StringComparer.Ordinal)
                .ToDictionary(g => g.Key, g => new Queue<BookmarkNode>(g), StringComparer.Ordinal);
            var keys = new FolderKeys(target);
            foreach (var node in children)
            {
                if (node.Site is { } site)
                {
                    if (!known.Add(site.Url)) continue;
                    target.Items.Add(BookmarkNode.Page(site with { Folder = target.Path }));
                    added++;
                }
                else
                {
                    if (!folders.TryGetValue(node.Label, out var sameName) || !sameName.TryDequeue(out var folder))
                    {
                        folder = new BookmarkNode(node.Label, keys.Claim(target.Path, node.Label));
                        target.Items.Add(folder);
                    }
                    Merge(folder, node.Children);
                }
            }
        }
        Merge(destination, incoming);
        Keep(root.Children);
        return added;
    }

    public int ReplaceBookmarksHtml(string html, string? source = null)
    {
        var incoming = ParseBookmarksHtml(html, out var dropped);
        if (!html.Contains("<DL", StringComparison.OrdinalIgnoreCase) || incoming.Count == 0 &&
            (dropped > 0 || !html.Contains("<!DOCTYPE NETSCAPE-Bookmark-file-1>", StringComparison.OrdinalIgnoreCase)))
            throw new InvalidDataException("Choose a bookmarks HTML export.");
        AdoptBookmarks(incoming, source);
        return Bookmarks.Count;
    }

    internal void AdoptBookmarks(IReadOnlyList<BookmarkNode> nodes, string? source,
        string lastFolder = "", IEnumerable<string>? expanded = null)
    {
        Keep(nodes);
        BookmarkImportSource = source;
        var known = BookmarkFolders.Select(f => f.Path).ToHashSet(StringComparer.Ordinal);
        ExpandedBookmarkFolders = expanded == null ? [] : expanded.Where(known.Contains).ToHashSet(StringComparer.Ordinal);
        LastBookmarkFolder = known.Contains(lastFolder) ? lastFolder : "";
    }

    public static string ExportBookmarks(IEnumerable<Bookmark> bookmarks) =>
        new Library { Bookmarks = bookmarks.ToList() }.ExportBookmarks();

    public string ExportBookmarks()
    {
        var output = new StringBuilder("""
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
            <TITLE>Bookmarks</TITLE>
            <H1>Bookmarks</H1>
            <DL><p>
                <DT><H3 PERSONAL_TOOLBAR_FOLDER="true">Bookmarks bar</H3>
                <DL><p>

            """);
        void Line(int depth, string text) => output.Append(' ', depth * 4).Append(text).Append('\n');
        void Write(IReadOnlyList<BookmarkNode> nodes, int depth)
        {
            foreach (var node in nodes)
            {
                if (node.Site is { } site)
                {
                    if (ImportArc.Page(site.Url) is { } address)
                        Line(depth, $"<DT><A HREF=\"{WebUtility.HtmlEncode(address.AbsoluteUri)}\">{WebUtility.HtmlEncode(site.Title)}</A>");
                }
                else
                {
                    Line(depth, $"<DT><H3>{WebUtility.HtmlEncode(node.Label)}</H3>");
                    Line(depth, "<DL><p>");
                    Write(node.Children, depth + 1);
                    Line(depth, "</DL><p>");
                }
            }
        }
        Write(BookmarkTree(), 2);
        Line(1, "</DL><p>");
        Line(0, "</DL><p>");
        return output.ToString();
    }
}
