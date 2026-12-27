using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseBookmarkBar(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var handoff = prefs.OffersOtherBrowsers;
        var before = (prefs.Layout, prefs.Sidebar, prefs.ShowBookmarksBar, prefs.BookmarksInSidebar,
            prefs.BookmarksIconsOnly, prefs.BookmarksNewTabOnly, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
            prefs.BookmarksFromMenu, prefs.PrivateTabsInSeparateWindow, prefs.HideSidebarUntilHover);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.ShowBookmarksBar = prefs.BookmarksFromMenu = true;
        prefs.BookmarksIconsOnly = prefs.BookmarksInSidebar = prefs.BookmarksNewTabOnly = false;
        prefs.HideSidebarUntilHover = prefs.PrivateTabsInSeparateWindow = prefs.AlwaysShowAddress = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var library = app.Library(profile);
        library.AddBookmarkFolder("Reading");
        library.AddBookmarkFolder("Inside", "Reading");
        library.AddBookmark("Nested source", origin + "/nested", "Reading / Inside");
        library.AddBookmark("Story", origin + "/story", "Reading");
        library.AddBookmark("Review", origin + "/review", "Reading");
        library.AddBookmark("Analysis", origin + "/analysis", "Reading");
        for (var index = 0; index < 32; index++)
            library.AddBookmark($"Saved article {index}", origin + "/link-" + index, "");
        var first = new Tab();
        var space = new Workspace { Profile = profile, ActiveId = first.Id, Tabs = [first] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 990 });
        Button? Find(string title) => VisualChildren(window).OfType<Button>().FirstOrDefault(button =>
            button.IsVisible && AutomationProperties.GetName(button) == title);
        void Click(string label)
        {
            var button = Find(label) ?? throw new InvalidOperationException("Missing bookmark button " + label);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        void Menu(string label, string action)
        {
            var menu = Find(label)?.ContextMenu ?? throw new InvalidOperationException("Missing bookmark menu " + label);
            var choice = menu.Items.OfType<MenuItem>().Single(item => item.Header?.ToString() == action);
            Check(choice.IsEnabled, "Bookmark action available: " + action);
            choice.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
        }
        async Task Layout()
        {
            window.RefreshPreferences();
            await Idle(window, token);
            window.UpdateLayout();
        }
        try
        {
            await Layout();
            Check(Find("Reading") != null && Find("Saved article 0") != null && Find("More bookmarks") != null &&
                Find("Saved article 31") == null, "The measured bookmarks bar overflows to a menu.");
            var width = Find("Saved article 0")!.ActualWidth;
            prefs.BookmarksIconsOnly = true;
            await Layout();
            Check(Find("Saved article 0")!.ActualWidth < width && Find("Reading")!.ActualWidth > Find("Saved article 0")!.ActualWidth,
                "Icons only preserves folder names.");
            prefs.BookmarksInSidebar = true;
            prefs.BookmarksIconsOnly = false;
            await Layout();
            Check(Find("More bookmarks") == null && Find("Story") == null, "Sidebar bookmarks start with folders closed.");
            Click("Reading");
            await Idle(window, token);
            Check(Find("Story") != null && Find("Nested source") == null, "Only the first level opened inline.");
            Click("Inside");
            await Idle(window, token);
            Check(Find("Nested source") != null, "Nested folders open in place.");
            prefs.Layout = TabLayout.AcrossTop;
            await Layout();
            var position = Find("Reading")!.TranslatePoint(new Point(), window);
            Check(position.Y > BookmarksBar.height / 2 && Find("More bookmarks") != null, "The bar sits below the tab strip.");
            prefs.Layout = TabLayout.Sidebar;
            prefs.Sidebar = SidebarState.Hidden;
            prefs.BookmarksInSidebar = false;
            await Layout();
            Check(Find("Reading") == null, "Folding hides the bookmarks bar with the tabs.");
            prefs.AddressAbovePage = prefs.AlwaysShowAddress = true;
            await Layout();
            Check(Find("Reading") != null, "Folding keeps the bar below the address above the page.");
            prefs.AlwaysShowAddress = false;
            prefs.BookmarksNewTabOnly = true;
            await Layout();
            Click("Saved article 0");
            await WaitFor(window.GetPage(first), "/link-0", token);
            Check(Find("Reading") == null && first == window.Active && space.Tabs.Count == 1, "A bookmark takes over a blank tab.");
            prefs.BookmarksNewTabOnly = false;
            prefs.Sidebar = SidebarState.Full;
            await Layout();
            window.TestBrowsers = [new("Windows test", @"X:\TestBrowser.exe")];
            prefs.OffersOtherBrowsers = true;
            MenuItem? BrowserChoice(Button target)
            {
                var menu = BrowserWindow.PrepareTabMenu(target)!;
                menu.RaiseEvent(new RoutedEventArgs(ContextMenu.OpenedEvent, menu));
                return menu.Items.OfType<MenuItem>().SingleOrDefault(item => item.Header?.ToString() == "Open in Another Browser")?
                    .Items.OfType<MenuItem>().Single();
            }
            Button ForTab(Tab tab) => VisualChildren(window).OfType<Button>().Single(button =>
                button.IsVisible && AutomationProperties.GetName(button) == tab.Label);
            var browser = BrowserChoice(ForTab(first))!;
            browser.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            Check(window.TestBrowserRequest?.ArgumentList.Single() == first.Url, "A tab offers its own web address.");
            var fromBookmark = BrowserChoice(Find("Saved article 1")!)!;
            prefs.OffersOtherBrowsers = false;
            fromBookmark.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            Check(window.TestBrowserRequest?.ArgumentList.Single() == first.Url &&
                BrowserChoice(Find("Saved article 1")!) == null, "A stale browser action respects the current preference.");
            prefs.OffersOtherBrowsers = true;
            BrowserChoice(Find("Saved article 1")!)!.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            Check(window.TestBrowserRequest?.ArgumentList.Single() == origin + "/link-1",
                "The bookmark menu offers the saved address independently of the visible tab.");
            Menu("Reading", "Open all in tab group");
            await Idle(window, token);
            var group = space.Groups.Single(row => row.Name == "Reading");
            Check(space.Tabs.Count(tab => tab.GroupId == group.Id) == 3 && window.Active?.Url == origin + "/story",
                "Open all groups only the immediate sites, in folder order.");
            Menu("Saved article 1", "Open in Split View");
            await Idle(window, token);
            Check(space.Splits.Single().Count == 2 && window.Active?.Url == origin + "/link-1",
                "A bookmark opens alongside the foreground page.");
            Menu("Saved article 2", "Open in private tab");
            await Idle(window, token);
            Check(window.Active is { Private: true } && window.Active.Url == origin + "/link-2",
                "The bookmark opens in a foreground private tab.");
            // The local fixture serves the same document title on every route.
            window.Active!.Name = "Private handoff fixture";
            await Layout();
            Check(BrowserChoice(Find("Saved article 1")!) == null && BrowserChoice(ForTab(window.Active!)) == null,
                "The same bookmark and the current tab omit browser handoff in private browsing.");
        }
        finally
        {
            prefs.OffersOtherBrowsers = handoff;
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.Layout, prefs.Sidebar, prefs.ShowBookmarksBar, prefs.BookmarksInSidebar,
                prefs.BookmarksIconsOnly, prefs.BookmarksNewTabOnly, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
                prefs.BookmarksFromMenu, prefs.PrivateTabsInSeparateWindow, prefs.HideSidebarUntilHover) = before;
            app.PreferencesChanged();
        }
    }
}
