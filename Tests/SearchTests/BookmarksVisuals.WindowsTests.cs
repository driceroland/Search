using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseBookmarksVisuals(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest, "Bookmarks visuals use an isolated test profile.");
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.ShowBookmarksBar, prefs.BookmarksInSidebar,
            prefs.BookmarksIconsOnly, prefs.BookmarksNewTabOnly, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
            prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.SiteIcons, prefs.Look, prefs.BookmarksFromMenu, prefs.LazyTabs);
        prefs.Layout = TabLayout.AcrossTop;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 256;
        prefs.ShowBookmarksBar = prefs.InstantMotion = prefs.SiteIcons = prefs.LazyTabs = true;
        prefs.BookmarksInSidebar = prefs.BookmarksIconsOnly = prefs.BookmarksNewTabOnly = false;
        prefs.AlwaysShowAddress = prefs.AddressAbovePage = prefs.HideSidebarUntilHover = false;
        prefs.Look = Look.Dark;

        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var library = app.Library(profile);
        library.AddBookmarkFolder("Reading");
        library.AddBookmarkFolder("Inner", "Reading");
        library.AddBookmarkFolder("Empty", "Reading");
        var story = library.AddBookmark("Story", origin + "/bookmark-story", "Reading")!;
        library.AddBookmark("Review", origin + "/bookmark-review", "Reading");
        library.AddBookmark("Nested", origin + "/bookmark-nested", "Reading / Inner");
        var titled = library.AddBookmark("Short title", origin + "/bookmark-short")!;
        var unnamed = library.AddBookmark("Untitled mark", origin + "/bookmark-unnamed")!;
        library.EditBookmark(unnamed, " ", unnamed.Url, "");
        var unnamedLabel = library.Bookmarks.Single(site => site.Url == unnamed.Url).Label;
        var longTitle = new string('W', 120);
        library.AddBookmark(longTitle, origin + "/bookmark-long");
        for (var index = 0; index < 5; index++)
            library.AddBookmark($"Extra bookmark {index}", origin + "/bookmark-extra-" + index);
        library.AddBookmarkFolder("Overflow folder");
        library.AddBookmark("Overflow child", origin + "/bookmark-child", "Overflow folder");
        var expected = library.BookmarkTree().Select(node => node.Label).ToArray();
        var icon = new DrawingImage(new GeometryDrawing(Brushes.CornflowerBlue, null, new RectangleGeometry(new Rect(0, 0, 8, 8))));
        app.TileIcons.Keep(profile + "-other", new Uri(origin), icon);

        var active = new Tab();
        var space = new Workspace { Profile = profile, ActiveId = active.Id, Tabs = [active] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 850, Height = 670 });
        FrameworkElement Named(string name) => VisualChildren(window).OfType<FrameworkElement>()
            .Single(element => element.IsVisible && AutomationProperties.GetName(element) == name);
        Button ButtonIn(FrameworkElement area, string name) => VisualChildren(area).OfType<Button>()
            .Single(button => button.IsVisible && AutomationProperties.GetName(button) == name);
        Button[] Buttons(FrameworkElement area) => VisualChildren(area).OfType<Button>().Where(button => button.IsVisible).ToArray();
        Rect Bounds(FrameworkElement item, FrameworkElement area) => new(item.TranslatePoint(default, area), item.RenderSize);
        void InvokeBookmark(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        async Task Layout(bool refresh = false)
        {
            if (refresh) window.RefreshPreferences();
            await Idle(window, token);
            window.UpdateLayout();
        }
        async Task<ContextMenu> Open(Button button)
        {
            InvokeBookmark(button);
            var popup = PresentationSource.CurrentSources.OfType<PresentationSource>()
                .SelectMany(source => VisualChildren(source.RootVisual)).OfType<ContextMenu>()
                .Single(menu => menu.IsOpen && menu.PlacementTarget == button);
            await Layout();
            return popup;
        }
        static MenuItem Item(ItemsControl menu, string name) => menu.Items.OfType<MenuItem>()
            .Single(item => AutomationProperties.GetName(item) == name || Equals(item.Header, name));

        try
        {
            await Layout();
            var bar = Named("Bookmarks bar");
            var folder = ButtonIn(bar, "Reading");
            var normal = ButtonIn(bar, titled.Label);
            var bare = ButtonIn(bar, unnamedLabel);
            var overflow = ButtonIn(bar, "More bookmarks");
            var normalWidth = normal.ActualWidth;
            Check(bar.ClipToBounds && Math.Abs(bar.ActualHeight - 30) < 1 &&
                Math.Abs(Bounds(folder, bar).Left - 10) < 1 && Math.Abs(Bounds(overflow, bar).Right - (bar.ActualWidth - 6)) < 1 &&
                Math.Abs(overflow.ActualWidth - 22) < 1 && Math.Abs(bare.ActualWidth - 22) < 1 && folder.ActualHeight == 22,
                "The 30 DIP bookmarks bar aligns 22 DIP controls and puts overflow at its trailing edge.");
            Check(Equals(normal.ToolTip, titled.Url) && Equals(bare.ToolTip, unnamed.Url) &&
                !VisualChildren(normal).OfType<Image>().Any(), "Named and unnamed marks expose their addresses without borrowing another profile's icon.");
            app.TileIcons.Keep(profile, new Uri(origin), icon);
            await Layout(refresh: true);
            bar = Named("Bookmarks bar");
            normal = ButtonIn(bar, titled.Label);
            Check(VisualChildren(normal).OfType<Image>().Any(mark => mark.Source == icon) && Math.Abs(normal.ActualWidth - normalWidth) < 1,
                "The current profile's cached icon replaces the fallback in the same footprint.");
            prefs.SiteIcons = false;
            await Layout(refresh: true);
            bar = Named("Bookmarks bar");
            normal = ButtonIn(bar, titled.Label);
            Check(!VisualChildren(normal).OfType<Image>().Any(), "Turning off site icons restores the bookmark letter.");
            window.Activate();
            Check(normal.Focus(), "Each visible bookmark can receive keyboard focus.");
            window.Width = 485;
            await Layout();
            overflow = ButtonIn(bar, "More bookmarks");
            Check(normal.IsKeyboardFocused && ButtonIn(bar, titled.Label) == normal &&
                Buttons(bar).Where(button => button != overflow).All(button => Bounds(button, bar).Right <= Bounds(overflow, bar).Left - 3),
                "A resize keeps a visible bookmark's keyboard focus and leaves room for overflow.");
            var hidden = expected.Skip(Buttons(bar).Length - 1).ToArray();
            Check(overflow.Focus(), "The overflow button can receive keyboard focus.");
            var menu = await Open(overflow);
            Check(menu.IsOpen && menu.PlacementTarget == overflow && menu.Placement == PlacementMode.Bottom &&
                Equals(menu.Resources[SystemParameters.MenuPopupAnimationKey], PopupAnimation.None) &&
                menu.Items.OfType<MenuItem>().Select(item => AutomationProperties.GetName(item)).SequenceEqual(hidden),
                "The native, instant overflow menu contains precisely the hidden suffix in bookmark order.");
            var nested = Item(menu, "Overflow folder");
            Check(nested.Items.Count == 1 && !Equals(AutomationProperties.GetName((MenuItem)nested.Items[0]), "Overflow child"),
                "Overflow submenus defer building their children until opened.");
            nested.RaiseEvent(new RoutedEventArgs(MenuItem.SubmenuOpenedEvent));
            Check(Item(nested, "Overflow child") != null, "The overflow folder exposes its own saved bookmark.");
            menu.IsOpen = false;
            await Layout();
            Check(overflow.IsKeyboardFocused, "Closing overflow returns keyboard focus to its button.");
            window.Width = 850;
            await Layout();
            Check(ButtonIn(bar, hidden[0]).Focus(), "A bookmark that fits again can receive keyboard focus.");
            window.Width = 485;
            await Layout();
            Check(overflow.IsKeyboardFocused, "Overflow receives keyboard focus when the focused bookmark no longer fits.");

            folder = ButtonIn(bar, "Reading");
            folder.Focus();
            menu = await Open(folder);
            var empty = Item(menu, "Empty");
            empty.RaiseEvent(new RoutedEventArgs(MenuItem.SubmenuOpenedEvent));
            Check(!Item(empty, "Empty folder").IsEnabled && Item(menu, "Open all in new tabs").IsEnabled,
                "A folder menu describes empty subfolders and offers Open All for its own sites.");
            menu.IsOpen = false;
            Item(menu, "Open all in new tabs").RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            Check(window.Active == active && space.Tabs.Skip(1).Select(tab => tab.Url).SequenceEqual(new[] { story.Url, origin + "/bookmark-review" }),
                "Folder Open All appends direct links in order and leaves the selected tab in front.");

            bar = Named("Bookmarks bar");
            var middle = new MouseButtonEventArgs(Mouse.PrimaryDevice, 0, MouseButton.Middle) { RoutedEvent = Mouse.MouseDownEvent };
            PlainInput(() => ButtonIn(bar, titled.Label).RaiseEvent(middle));
            await Layout();
            Check(middle.Handled && window.Active == active && space.Tabs.Count(tab => tab.Url == titled.Url) == 1,
                "Middle-click opens a bookmark behind the selected blank tab.");
            bar = Named("Bookmarks bar");
            Item(bar.ContextMenu, "Show icons only").RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            bar = Named("Bookmarks bar");
            normal = ButtonIn(bar, titled.Label);
            Check(prefs.BookmarksIconsOnly && Item(bar.ContextMenu, "Show icons only").IsChecked &&
                normal.ActualWidth == 22 && Equals(normal.ToolTip, titled.Label) &&
                ButtonIn(bar, "Reading").ActualWidth > normal.ActualWidth,
                "The checked Icons Only menu choice shows bookmark names on hover and keeps folder names visible.");
            Item(bar.ContextMenu, "Hide bookmarks bar").RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            Check(!prefs.ShowBookmarksBar && !VisualChildren(window).OfType<FrameworkElement>().Any(element =>
                element.IsVisible && AutomationProperties.GetName(element) == "Bookmarks bar"),
                "The bar context menu hides the bar and updates its setting.");
            prefs.ShowBookmarksBar = true;
            prefs.Layout = TabLayout.Sidebar;
            prefs.BookmarksInSidebar = true;
            await Layout(refresh: true);
            var side = Named("Sidebar bookmarks");
            normal = ButtonIn(side, titled.Label);
            Check(normal.Parent is WrapPanel && AutomationProperties.GetItemStatus(ButtonIn(side, "Reading")) == "Folded",
                "Sidebar icons only wraps sites into tiles while the folders keep their rows.");
            folder = ButtonIn(side, "Reading");
            Check(folder.Focus(), "A sidebar folder can receive keyboard focus.");
            InvokeBookmark(folder);
            await Layout();
            Check(ButtonIn(side, "Reading").IsKeyboardFocused && AutomationProperties.GetItemStatus(ButtonIn(side, "Reading")) == "Open" &&
                Bounds(ButtonIn(side, story.Label), side).X > Bounds(ButtonIn(side, titled.Label), side).X,
                "Opening an inline folder restores keyboard focus and places its sites at the next indentation.");
            prefs.Sidebar = SidebarState.Icons;
            await Layout(refresh: true);
            side = Named("Sidebar bookmarks");
            folder = ButtonIn(side, "Reading");
            Check(folder.Width == Metrics.iconTile && Buttons(side).All(button => AutomationProperties.GetName(button) != story.Label),
                "The compact sidebar keeps the folder as a tile even when its full sidebar row is open.");
            folder.Focus();
            menu = await Open(folder);
            Check(Item(menu, story.Label).IsEnabled, "Compact sidebar folders open the native menu.");
            menu.IsOpen = false;

            prefs.BookmarksInSidebar = false;
            prefs.BookmarksNewTabOnly = true;
            prefs.Sidebar = SidebarState.Hidden;
            await Layout(refresh: true);
            bar = Named("Bookmarks bar");
            InvokeBookmark(ButtonIn(bar, titled.Label));
            await WaitFor(window.GetPage(active), "/bookmark-short", token);
            await Layout();
            Check(window.Active == active && VisualChildren(window).OfType<FrameworkElement>().All(element =>
                AutomationProperties.GetName(element) != "Bookmarks bar" || !element.IsVisible),
                "On new tabs only keeps the folded sidebar's bookmark bar until the selected blank tab opens a page.");
            prefs.Layout = TabLayout.AcrossTop;
            prefs.Sidebar = SidebarState.Full;
            prefs.BookmarksFromMenu = false;
            await Layout(refresh: true);
            bool TabMenuHasBookmark() => VisualChildren(window).OfType<Button>().Any(button => BrowserWindow.PrepareTabMenu(button) is { } context &&
                context.Items.OfType<MenuItem>().Any(item => Equals(item.Header, "Edit bookmark…")));
            Check(!TabMenuHasBookmark(), "Bookmark commands are absent from tab menus when the setting is off.");
            prefs.BookmarksFromMenu = true;
            await Layout(refresh: true);
            Check(TabMenuHasBookmark(), "The tab menu provides Edit Bookmark for a saved page when bookmark commands are enabled.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.ShowBookmarksBar, prefs.BookmarksInSidebar,
                prefs.BookmarksIconsOnly, prefs.BookmarksNewTabOnly, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
                prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.SiteIcons, prefs.Look, prefs.BookmarksFromMenu, prefs.LazyTabs) = saved;
            app.PreferencesChanged();
        }
    }
}
