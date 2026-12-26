using System.Windows.Automation;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseHistoryVisuals(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "History visuals use an isolated profile and a loopback origin.");
        var prefs = app.Prefs;
        var saved = (prefs.SaveHistory, prefs.SiteIcons, prefs.InstantMotion, prefs.CloseAfterHours);
        prefs.SaveHistory = false;
        prefs.SiteIcons = prefs.InstantMotion = true;
        prefs.CloseAfterHours = 12;

        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var library = app.Library(profile);
        var yesterday = new DateTimeOffset(DateTime.Today.AddDays(-1).AddHours(18));
        var visits = Enumerable.Range(0, 160).Select(index => new Visit($"History fixture {index:D3}",
            origin + "/history-fixture-" + index, yesterday.AddMinutes(-index))).ToArray();
        var older = new Visit("Older history fixture", origin + "/history-older", yesterday.AddDays(-1));
        library.ImportHistory([.. visits, older]);
        var reopen = new Archived(Guid.NewGuid(), origin + "/archive-reopen", "Reopen fixture", yesterday);
        var remove = new Archived(Guid.NewGuid(), origin + "/archive-remove", "Remove fixture", yesterday.AddMinutes(-1));
        var other = new Archived(Guid.NewGuid(), origin + "/archive-other", "Other fixture", yesterday.AddDays(-1));
        library.ArchivedTabs = [reopen, remove, other];
        var icon = BitmapSource.Create(1, 1, 96, 96, PixelFormats.Bgra32, null, new byte[] { 200, 80, 50, 255 }, 4);
        icon.Freeze();
        app.TileIcons.Keep(profile, new Uri(origin), icon);

        var tab = new Tab();
        var space = new Workspace { Profile = profile, ActiveId = tab.Id, Tabs = [tab] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 900, Height = 820 });
        T Named<T>(string name) where T : FrameworkElement => VisualChildren(window).OfType<T>()
            .Single(element => element.IsVisible && AutomationProperties.GetName(element) == name);
        bool HasText(string text) => VisualChildren(window).OfType<TextBlock>()
            .Any(element => element.IsVisible && element.Text == text);
        bool HasButton(string name) => VisualChildren(window).OfType<Button>()
            .Any(element => element.IsVisible && AutomationProperties.GetName(element) == name);
        async Task Layout()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }

        try
        {
            await Layout();
            window.Activate();
            window.ShowLibrary(LibraryPage.History);
            await Layout();
            var historyTab = window.Active;
            foreach (var name in new[] { "Select history", "Import History", "Export History", "Clear history" })
                CheckActionPill(Named<Button>(name));
            var search = Named<TextBox>("Search history");
            var visitsList = Named<ItemsControl>("History visits");
            var scroll = VisualChildren(visitsList).OfType<ScrollViewer>().Single();
            var first = Named<Button>(visits[0].Title);
            Check(search.IsKeyboardFocused && scroll.CanContentScroll && visitsList.MaxHeight == 420 &&
                HasText("Yesterday") && HasText("161 pages") && first.Padding == new Thickness(14, 9, 14, 9) &&
                VisualChildren(first).OfType<Border>().Any(border =>
                    border.Width == 16 && border.Height == 16 && border.Background is ImageBrush mark && mark.ImageSource == icon),
                "History focuses the search field and draws dated rows with the expected insets, count and cached site icon.");
            Check(visitsList.ItemContainerGenerator.ContainerFromIndex(125) == null,
                "History realizes only rows near the viewport.");
            scroll.ScrollToBottom();
            await Layout();
            Check(HasButton(older.Title) && !HasButton("Show more history"), "Scrolling reaches older visits in the same list.");

            search.Text = "history fixture 00";
            await Layout();
            Check(HasText("10 pages") && scroll.VerticalOffset == 0 && HasButton(visits[0].Title),
                "Filtering updates the page count and returns to the top.");
            var selected = Named<Button>(visits[0].Title);
            Invoke(window, "Select history");
            await Layout();
            foreach (var name in new[] { "Select all history", "Remove selected history", "Cancel history selection" })
                CheckActionPill(Named<Button>(name));
            Check(Named<Button>("Remove selected history") is { IsEnabled: false, Opacity: < 1 },
                "Remove dims both its label and rim when no visits are selected.");
            Invoke(window, visits[0].Title);
            await Layout();
            Check(Named<Button>("Remove selected history") is { IsEnabled: true, Opacity: 1 } &&
                ReferenceEquals(selected, Named<Button>(visits[0].Title)) &&
                AutomationProperties.GetItemStatus(selected) == "Selected" && HasText("1 selected"),
                "Selection exposes the picked row and count without replacing the row.");
            search.Text = "history fixture 000";
            await Layout();
            search.Focus();
            window.RunShortcut(Key.A, ModifierKeys.Control);
            Check(HasText("1 selected"), "Filtering retains the selected visit that still matches.");
            search.Text = "history fixture 00";
            await Layout();
            Check(search.Focus() && !window.TakeHistoryPickKey(Key.A, ModifierKeys.Control) && HasText("1 selected"),
                "The focused search entry keeps its text editing shortcuts.");
            Check(Named<Button>(visits[0].Title).Focus() && window.RunShortcut(Key.A, ModifierKeys.Control) && HasText("10 selected"),
                "Ctrl+A picks the complete filtered result when a history row has focus.");
            Check(window.RunShortcut(Key.Escape, ModifierKeys.None) && HasText("10 pages"),
                "Escape leaves selection mode and keeps the filtered History open.");
            Check(Named<Button>(visits[0].Title).Focus(), "A visit can receive keyboard focus.");
            Invoke(window, "Remove " + visits[0].Title);
            await Layout();
            Check(HasText("9 pages") && library.History.All(item => item.Key != visits[0].Key) && window.Active == historyTab,
                "The row remove action forgets the visit without navigating.");

            window.ShowArchive();
            await Layout();
            CheckActionPill(Named<Button>("Clear archived tabs"));
            var archive = Named<TextBox>("Search the tabs Search closed");
            Check(archive.IsKeyboardFocused && HasText("3 tabs") && HasText("· kept for 30 days") &&
                Named<Button>("Reopen " + remove.Title).Padding == new Thickness(14, 9, 14, 9),
                "Archive focuses its search and shares the History row metrics, with a retention count in the footer.");
            Check(Named<Button>("Reopen " + remove.Title).Focus(), "An archived tab can receive keyboard focus.");
            Invoke(window, "Remove " + remove.Title);
            await Layout();
            Check(library.ArchivedTabs.Count == 2 && HasText("2 tabs") && window.Active == historyTab,
                "The Archive row action removes just that entry.");
            Invoke(window, "Reopen " + reopen.Title);
            await Layout();
            await WaitFor(window.GetPage(window.Active!), "/archive-reopen", token);
            Check(window.Active?.Url == reopen.Url && library.ArchivedTabs.SequenceEqual([other]),
                "Opening an archived tab restores it in this space and consumes its archive entry.");

            window.ShowArchive();
            await Layout();
            archive = Named<TextBox>("Search the tabs Search closed");
            archive.Text = "no matching archive tab";
            await Layout();
            Check(HasText("Nothing matches.") && HasText("0 tabs"), "Archive reports when its search matches no tabs.");
            Invoke(window, "Clear archived tabs");
            Invoke(window, "Clear archive search");
            await Layout();
            Check(library.ArchivedTabs.Count == 0 && HasText("Nothing yet. Tabs Search closes for you land here.") &&
                !HasButton("Clear archived tabs"), "Clear empties the entire Archive, even with a filter active.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.SaveHistory, prefs.SiteIcons, prefs.InstantMotion, prefs.CloseAfterHours) = saved;
            app.PreferencesChanged();
        }
    }
}
