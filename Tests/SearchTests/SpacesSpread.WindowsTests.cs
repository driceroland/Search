using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSpacesSpread(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.UsesSpaces, prefs.SpacesSpread, prefs.SpacesSpreadPages, prefs.Layout, prefs.Sidebar,
            prefs.SidebarOnRight, prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.SearchSuggestions);
        prefs.UsesSpaces = prefs.SpacesSpread = prefs.SpacesSpreadPages = prefs.InstantMotion = true;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarOnRight = prefs.HideSidebarUntilHover = prefs.SearchSuggestions = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var otherProfile = "Profile-" + Guid.NewGuid().ToString("N");
        var front = new Tab { Url = origin + "/spread-front", Title = "Spread front" };
        var unseen = new Tab { Url = origin + "/spread-parked", Title = "Spread parked" };
        var later = new Tab { Url = origin + "/spread-later", Title = "Spread later" };
        var chosen = new Tab { Url = origin + "/spread-chosen", Title = "Spread chosen" };
        var work = new Workspace { Name = "Spread studio", Profile = profile, Tabs = [front], ActiveId = front.Id, Color = "#396D8D" };
        var reading = new Workspace { Name = "Spread reading", Profile = profile, Tabs = [unseen, later, chosen], ActiveId = unseen.Id };
        var separate = new Workspace { Name = "Spread separate", Profile = otherProfile };
        var library = app.Library(profile);
        library.SharedPins.Add(new("Spread shared pin", origin + "/spread-shared"));
        library.Bookmarks.Add(new Bookmark("Spread bookmark", origin + "/spread-bookmark"));
        var window = app.OpenWindow(new WindowSession { Width = 1150, Height = 680, SpaceId = work.Id, Spaces = [work, reading, separate] });
        BrowserWindow? secret = null;

        FrameworkElement? Find(string name, DependencyObject? scope = null) => VisualChildren(scope ?? window)
            .OfType<FrameworkElement>().FirstOrDefault(item => item.IsVisible && AutomationProperties.GetName(item) == name);
        FrameworkElement? Spread() => Find("Spaces spread");
        void Click(string name, DependencyObject? scope = null)
        {
            var button = Find(name, scope) as Button ?? throw new InvalidOperationException("Missing spread button " + name);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        async Task Layout()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }

        try
        {
            await Layout();
            var page = window.GetPage(front);
            await WaitFor(page, "/spread-front", token);
            await page.Execute("window.spreadRetained = 42");

            Click("Every space side by side");
            await Layout();
            var spread = Spread();
            Check(spread != null && Find("Spread studio space", spread) != null && Find("Spread reading space", spread) != null &&
                Find("Spread separate space", spread) != null, "The spread includes each window space side by side.");
            Check(Find("Spread shared pin", Find("Spread reading space", spread)) != null &&
                Find("Spread shared pin", Find("Spread separate space", spread)) == null,
                "Each panel shows only shared pins belonging to its profile.");
            Check(window.Active == front && !window.HasLivePage(unseen) && !window.HasLivePage(later) &&
                await page.Execute("window.spreadRetained") == "42", "The spread keeps the current WebView and leaves parked pages waiting.");

            var tray = Find("Spaces tray", spread)!;
            window.ShowLibrary(LibraryPage.Bookmarks);
            await Layout();
            Check(Find("Bookmarks page", Spread()) != null && Find("Spread bookmark", Spread()) != null && window.Active == front,
                "The Bookmarks command uses the native panel within the spread.");
            CheckActionPill((Button)Find("Add bookmark", Spread())!);
            var bookmarks = (Border)Find("Bookmarks page", Spread())!;
            var originalSize = bookmarks.RenderSize;
            window.ExecuteCommand("zoomIn");
            await Layout();
            Check(bookmarks.CornerRadius == new CornerRadius(10) && bookmarks.RenderSize == originalSize &&
                bookmarks.LayoutTransform.Value.IsIdentity && bookmarks.Child.Clip is { } clip &&
                !clip.FillContains(new Point(.5, .5)) && clip.FillContains(new Point(10, 10)) &&
                VisualChildren(bookmarks).OfType<DockPanel>().Any(item => item.LayoutTransform.Value.M11 > 1),
                "Zoom scales the Library inside a fixed, continuously rounded ten-point clip.");
            window.ExecuteCommand("zoomReset");
            await Layout();
            window.ShowDownloads();
            await Layout();
            Check(Find("Downloads page", Spread()) != null && window.Active == front, "Downloads opens beside the tray without opening a tab.");
            window.ShowSettingsCategory("Spaces & Pins");
            await Layout();
            Click("Advanced Spaces & Pins settings", Find("Settings page", Spread()));
            await Layout();
            Check(Find("Settings page", Spread()) is { } settingsPage && VisualChildren(settingsPage).OfType<CheckBox>()
                .Any(toggle => toggle.IsVisible && toggle.IsChecked == true && AutomationProperties.GetName(toggle) == "Every space side by side"),
                "Settings category requests target the Settings panel in the spread.");
            window.CloseSettings();
            await Layout();
            Check(Find("Space panels", Spread()) != null, "Closing Settings beside the spaces restores the space panels.");
            window.ShowLibrary(LibraryPage.History);
            await Layout();
            Check(Find("History page", Spread()) != null && Find("Search history", Spread()) is TextBox,
                "The History command opens its normal searchable panel.");
            window.ShowArchive();
            await Layout();
            Check(Find("Archived Tabs page", Spread()) != null, "The Archive command opens in the spread.");
            Click("Spaces", Find("Spaces tray", Spread()));
            await Layout();
            Check(Find("Space panels", Spread()) != null && work.Tabs.Count == 1,
                "Returning to Spaces leaves the active space's tab row unchanged.");

            prefs.SidebarOnRight = true;
            window.RefreshPreferences();
            await Layout();
            var right = Spread()!;
            var rightTray = Find("Spaces tray", right)!;
            Check(rightTray.TranslatePoint(new Point(), right).X > 0 && tray != rightTray,
                "The spread follows the configured sidebar edge.");

            Click("Close Spread parked", Find("Spread reading space", right));
            await Layout();
            Check(window.Active == front && reading.Active == later && !reading.Tabs.Contains(unseen) && Spread() != null,
                "Closing a parked tab retains the current space and updates the parked selection.");
            Click("Spread chosen", Find("Spread reading space", Spread()));
            await Layout();
            Check(window.Active == chosen && Spread() == null && !window.HasLivePage(later),
                "Selecting a parked tab takes its space without loading its previous active tab.");

            window.ShowSpacesSpread();
            await Layout();
            Check(window.RunShortcut(Key.Escape, ModifierKeys.None), "Escape handles the spaces spread.");
            await Layout();
            Check(Spread() == null && window.Active == chosen, "Escape gives the current page its normal width.");

            prefs.SpacesSpreadPages = false;
            window.ShowSpacesSpread();
            await Layout();
            Click("Settings", Find("Spaces tray", Spread()));
            await Layout();
            Check(Spread() == null && window.Active?.Url == Address.Settings,
                "With companion pages disabled, the tray opens Settings in the normal tab.");

            secret = app.OpenWindow(new WindowSession { PrivateWindow = true, Spaces = [new Workspace { Profile = profile }] });
            secret.ShowSpacesSpread();
            await Idle(secret, token);
            Check(!secret.CanShowSpacesSpread && !VisualChildren(secret).OfType<FrameworkElement>().Any(item =>
                AutomationProperties.GetName(item) == "Spaces spread"), "A private window never exposes the spaces spread.");
        }
        finally
        {
            secret?.CloseRequested();
            window.CloseRequested();
            (prefs.UsesSpaces, prefs.SpacesSpread, prefs.SpacesSpreadPages, prefs.Layout, prefs.Sidebar,
                prefs.SidebarOnRight, prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.SearchSuggestions) = before;
        }
    }
}
