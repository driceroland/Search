using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private FrameworkElement MakeBookmarksBar()
    {
        var roots = Library.BookmarkTree();
        var bar = new Grid { Height = BookmarksBar.height, Background = Brushes.Transparent, ClipToBounds = true };
        AutomationProperties.SetName(bar, "Bookmarks bar");
        var line = new StackPanel
        {
            Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left,
            Margin = new Thickness(BookmarksBar.air, 0, BookmarksBar.air - 4, 0)
        };
        bar.Children.Add(line);
        bar.ContextMenu = BookmarkBarMenu();
        bar.SizeChanged += (_, _) =>
        {
            if (bar.ActualWidth <= 0) return;
            line.Children.Clear();
            var widths = new List<double>();
            var buttons = new List<Button>();
            var used = 2 * BookmarksBar.air;
            foreach (var node in roots)
            {
                var button = BookmarkButton(node, side: false);
                button.Measure(new Size(double.PositiveInfinity, BookmarksBar.height));
                widths.Add(button.DesiredSize.Width);
                buttons.Add(button);
                used += button.DesiredSize.Width + (buttons.Count > 1 ? BookmarksBar.gap : 0);
                if (used > bar.ActualWidth) break;
            }
            var count = (int)BookmarksBar.fit(widths, bar.ActualWidth);
            foreach (var button in buttons.Take(count))
            {
                if (line.Children.Count > 0) button.Margin = new Thickness(BookmarksBar.gap, 0, 0, 0);
                line.Children.Add(button);
            }
            if (count == roots.Count) return;
            var more = ToolButton("\uE96F", "More bookmarks", anchor =>
                Design.ShowMenu(anchor, BookmarkMenu(roots.Skip(count))));
            more.Content = Design.Text("»", "Muted", 17);
            more.Width = BookmarksBar.more - 4;
            more.Padding = new Thickness(0);
            more.Margin = new Thickness(4, 0, 0, 0);
            line.Children.Add(more);
        };
        return bar;
    }

    private ContextMenu BookmarkBarMenu()
    {
        var menu = Design.Menu([
            ("New folder…", () => NewBookmarkFolder()),
            ("", null),
            ("Show icons only", () => { Prefs.BookmarksIconsOnly = !Prefs.BookmarksIconsOnly; app.PreferencesChanged(); }),
            ("Show bookmarks…", () => ShowLibrary(LibraryPage.Bookmarks)),
            ("Hide bookmarks bar", () => ExecuteCommand("bookmarks.bar"))
        ]);
        ((MenuItem)menu.Items[2]).IsChecked = Prefs.BookmarksIconsOnly;
        return menu;
    }

    private void AddSideBookmarks(StackPanel list)
    {
        var roots = Library.BookmarkTree();
        if (roots.Count == 0) return;
        var panel = new StackPanel { ContextMenu = BookmarkBarMenu() };
        AutomationProperties.SetName(panel, "Sidebar bookmarks");
        void Rows(IReadOnlyList<BookmarkNode> nodes, int depth)
        {
            WrapPanel? tiles = null;
            foreach (var node in nodes)
            {
                var button = BookmarkButton(node, side: true);
                if (!icons && Prefs.BookmarksIconsOnly && !node.IsFolder)
                {
                    if (tiles == null)
                    {
                        tiles = new WrapPanel { Margin = new Thickness(Indent(), 0, 0, 0) };
                        panel.Children.Add(tiles);
                    }
                    button.Width = 28;
                    button.Margin = new Thickness(0, 0, 2, 2);
                    tiles.Children.Add(button);
                }
                else
                {
                    tiles = null;
                    button.Margin = new Thickness(Indent(), 0, 0, 2);
                    panel.Children.Add(button);
                    if (node.IsFolder && !icons && Library.ExpandedBookmarkFolders.Contains(node.Path))
                        Rows(node.Children, depth + 1);
                }
            }
            double Indent() => Math.Min(depth * 13, Math.Max(0, LiveColumnWidth - 92));
        }
        Rows(roots, 0);
        list.Children.Add(panel);
        var line = Design.Line();
        line.Margin = new Thickness(6, 5, 6, 6);
        list.Children.Add(line);
    }

    private FrameworkElement BookmarkIcon(BookmarkNode node, bool inline = false)
    {
        if (node.Site is not { } site) return Design.Icon(inline && Library.ExpandedBookmarkFolders.Contains(node.Path)
            ? "\uE838" : "\uE8B7", "Muted", 14);
        if (Prefs.SiteIcons && web.Values.FirstOrDefault(page => !page.Tab.Private && page.Profile == CurrentProfile &&
            page.Tab.Url == site.Url && page.Favicon != null)?.Favicon is { } icon)
            return new Image { Source = icon, Height = 14, Width = 14 };
        var first = Address.Pretty(site.Url).EnumerateRunes().FirstOrDefault().ToString();
        var letter = Design.Text(first.ToUpperInvariant(), "Muted", 11);
        letter.HorizontalAlignment = HorizontalAlignment.Center;
        letter.VerticalAlignment = VerticalAlignment.Center;
        var badge = new Border { Width = 16, Height = 16, CornerRadius = new CornerRadius(4), Child = letter };
        Design.Use(badge, Border.BackgroundProperty, "Tile");
        return badge;
    }

    private Button BookmarkButton(BookmarkNode node, bool side)
    {
        var inline = side && !icons;
        var compact = side && icons || node.Site != null && (Prefs.BookmarksIconsOnly || node.Site.Unnamed);
        var row = new DockPanel { LastChildFill = !compact, VerticalAlignment = VerticalAlignment.Center };
        var image = BookmarkIcon(node, inline);
        image.VerticalAlignment = VerticalAlignment.Center;
        row.Children.Add(image);
        if (!compact)
        {
            var name = Design.Text(node.Label, side ? "Ink" : "Muted", side ? 13 : 12);
            name.Margin = new Thickness(5, 0, 0, 0);
            name.TextTrimming = TextTrimming.CharacterEllipsis;
            name.VerticalAlignment = VerticalAlignment.Center;
            row.Children.Add(name);
        }
        Button? button = null;
        button = Design.Button(row, node.Label, () =>
        {
            if (node.Site != null) PickBookmark(node.Site);
            else if ((Keyboard.Modifiers & Ctrl) != 0) OpenFolder(node);
            else if (inline)
            {
                Library.ToggleBookmarkFolder(node.Path);
                DrawChrome();
                app.Dirty();
            }
            else Design.ShowMenu(button!, BookmarkMenu(node.Children));
        });
        if (side && icons) button.Height = Metrics.iconTile;
        button.Padding = new Thickness(compact ? 4 : 7, 0, compact ? 4 : 7, 0);
        if (!side) button.MaxWidth = 180;
        if (inline && !compact) button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.ContextMenu = BookmarkActions(node);
        BookmarkMiddleClick(button, node);
        return button;
    }

    private void BookmarkMiddleClick(UIElement element, BookmarkNode node)
    {
        element.PreviewMouseDown += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Middle) return;
            args.Handled = true;
            if (node.Site is { } site) PickBookmark(site, separate: true);
            else OpenFolder(node);
        };
    }

    private ContextMenu BookmarkMenu(IEnumerable<BookmarkNode> nodes)
    {
        var menu = new ContextMenu();
        Populate(menu, nodes);
        return menu;

        void Populate(ItemsControl parent, IEnumerable<BookmarkNode> entries)
        {
            foreach (var node in entries)
            {
                var item = new MenuItem { Header = Design.Text(node.Label), Icon = BookmarkIcon(node) };
                if (node.Site is { } site) item.Click += (_, _) => PickBookmark(site);
                else
                {
                    item.Items.Add(new MenuItem());
                    item.SubmenuOpened += (_, args) =>
                    {
                        if (args.OriginalSource != item) return;
                        item.Items.Clear();
                        Populate(item, node.Children);
                    };
                }
                BookmarkMiddleClick(item, node);
                parent.Items.Add(item);
            }
            if (parent.Items.Count == 0) parent.Items.Add(new MenuItem { Header = "Empty folder", IsEnabled = false });
        }
    }

    private ContextMenu BookmarkActions(BookmarkNode node)
    {
        if (node.Site is { } site)
        {
            var menu = Design.Menu([
                ("Open in new tab", () => OpenTab(site.Url, Active?.Private == true)),
                ("Open in private tab", () => OpenTab(site.Url, isPrivate: true)),
                ("Open in new window", () => OpenBookmarksWindow([site])),
                ("Open in Split View", () => OpenBookmarkSplit(site)),
                ("", null),
                ("Copy address", () => CopyAddress(site.Url, false)),
                ("Copy clean address", () => CopyAddress(site.Url, true)),
                ("Edit bookmark…", () => EditBookmark(site)),
                ("Remove bookmark", () => { if (Library.RemoveBookmark(site)) BookmarksChanged(); })
            ]);
            ((MenuItem)menu.Items[3]).IsEnabled = Active is { } anchor && !Address.IsInternal(anchor.Url);
            var move = new MenuItem { Header = "Move to" };
            move.SubmenuOpened += (_, args) =>
            {
                if (args.OriginalSource != move) return;
                move.Items.Clear();
                if (node.InFolder) AddTarget("", "Top level");
                foreach (var path in Library.BookmarkFolderPaths())
                    if (path != node.Path) AddTarget(path, path);
                void AddTarget(string destination, string label)
                {
                    var target = new MenuItem { Header = Design.Text(label) };
                    target.Click += (_, _) => { if (Library.MoveBookmark(site, destination)) BookmarksChanged(); };
                    move.Items.Add(target);
                }
            };
            move.Items.Add(new MenuItem());
            move.IsEnabled = node.InFolder || Library.BookmarkFolders.Count != 0 ||
                Library.Bookmarks.Any(bookmark => bookmark.Folder.Length != 0);
            menu.Items.Insert(menu.Items.Count - 1, move);
            return menu;
        }
        var sites = DirectBookmarks(node);
        var actions = Design.Menu([
            ("Open all in new tabs", () => OpenFolder(node)),
            ("Open all in tab group", () => OpenFolder(node, group: true)),
            ("Open all in new window", () => OpenBookmarksWindow(sites)),
            ("", null),
            ("New bookmark…", () => BookmarkEditor(folder: node.Path)),
            ("New folder…", () => NewBookmarkFolder(node.Path)),
            ("Rename folder…", () => RenameBookmarkFolder(node)),
            ("Move folder…", () => MoveBookmarkFolder(node)),
            ("Remove folder…", () => RemoveBookmarkFolder(node))
        ]);
        for (var index = 0; index < 3; index++) ((MenuItem)actions.Items[index]).IsEnabled = sites.Count != 0;
        return actions;
    }

    private static List<Bookmark> DirectBookmarks(BookmarkNode folder) =>
        folder.Children.Select(child => child.Site).OfType<Bookmark>().ToList();

    private void PickBookmark(Bookmark site, bool separate = false)
    {
        var behind = (separate || (Keyboard.Modifiers & Ctrl) != 0) && (Keyboard.Modifiers & Shift) == 0;
        if (!behind && libraryPanel == LibraryPage.Bookmarks)
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        }
        if (!behind && !separate && Active is { Url: Address.Blank, Pinned: false }) Navigate(site.Url);
        else OpenTab(site.Url, Active?.Private == true, foreground: !behind);
    }

    private void OpenFolder(BookmarkNode node, bool group = false)
    {
        var pages = DirectBookmarks(node);
        if (pages.Count == 0) return;
        var grouping = group ? new TabGroup { Name = node.Label } : null;
        if (grouping != null) browser.Space.Groups.Add(grouping);
        var tabs = pages.Select(item => new Tab { Url = item.Url, Title = item.Label,
            Private = PrivateWindow || Active?.Private == true, GroupId = grouping?.Id }).ToArray();
        browser.Space.Tabs.AddRange(tabs);
        if (group) Select(tabs[0]);
        else DrawChrome();
        app.Dirty();
    }

    private void OpenBookmarksWindow(IReadOnlyList<Bookmark> pages)
    {
        if (pages.Count == 0) return;
        var space = new Workspace { Name = browser.Space.Name, Profile = CurrentProfile,
            Tabs = pages.Select(item => new Tab { Url = item.Url, Title = item.Label }).ToList() };
        space.ActiveId = space.Tabs[0].Id;
        app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
    }

    private void OpenBookmarkSplit(Bookmark site)
    {
        if (Active is not { } anchor || Address.IsInternal(anchor.Url)) return;
        var other = browser.Open(site.Url, anchor.Private, select: false);
        if (browser.Split(anchor, other)) Select(other);
        else DrawChrome();
        app.Dirty();
    }

    internal void AddBookmarkMenu(TabPage page, CoreWebView2 core)
    {
        core.ContextMenuRequested += (_, args) =>
        {
            if (!Prefs.BookmarksFromMenu || !Address.IsBookmark(page.Tab.Url) || page.Profile != CurrentProfile ||
                args.ContextMenuTarget.Kind != CoreWebView2ContextMenuTargetKind.Page || args.ContextMenuTarget.HasLinkUri) return;
            var reload = args.MenuItems.FirstOrDefault(item => item.Name == "reload");
            if (reload == null) return;
            var entry = core.Environment.CreateContextMenuItem(BookmarkCommand(page.Tab), null, CoreWebView2ContextMenuItemKind.Command);
            var original = page.Tab.Url;
            entry.CustomItemSelected += (_, _) => Dispatcher.BeginInvoke(() =>
            {
                if (!closed && page.Profile == CurrentProfile && original == page.Tab.Url) BookmarkTab(page.Tab);
            });
            args.MenuItems.Insert(args.MenuItems.IndexOf(reload) + 1, entry);
        };
    }
}
