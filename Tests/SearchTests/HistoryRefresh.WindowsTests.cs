using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseHistoryRefresh(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "History refresh uses isolated profiles and a loopback origin.");
        var prefs = app.Prefs;
        var saved = (prefs.SaveHistory, prefs.CloseAfterHours, prefs.MirrorsTabs);
        prefs.SaveHistory = prefs.MirrorsTabs = false;
        prefs.CloseAfterHours = 12;

        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var otherProfile = "Profile-" + Guid.NewGuid().ToString("N");
        var library = app.Library(profile);
        var otherLibrary = app.Library(otherProfile);
        var now = DateTimeOffset.UtcNow;
        var visits = Enumerable.Range(0, 100).Select(index => new Visit($"Shared history {index:D3}",
            origin + "/live-history-" + index, now.AddDays(-2).AddSeconds(-index))).ToArray();
        var archived = Enumerable.Range(0, 80).Select(index => new Archived(Guid.NewGuid(), origin + "/live-archive-" + index,
            $"Shared archive {index:D3}", now.AddDays(-2).AddSeconds(-index))).ToArray();
        var recentVisit = new Visit("Shared history recent", origin + "/live-history-recent", now);
        var due = new Tab { Url = origin + "/live-archive-due", Title = "Shared archive due", LastUsed = now.AddDays(-2) };
        library.ImportHistory(visits);
        library.ArchivedTabs = archived.ToList();
        otherLibrary.ImportHistory([recentVisit]);
        var otherArchived = new Archived(Guid.NewGuid(), due.Url, due.Title!, now);
        otherLibrary.ArchivedTabs = [otherArchived];

        BrowserWindow? observer = null;
        BrowserWindow? editor = null;
        try
        {
            observer = Open();
            observer.ShowLibrary(LibraryPage.History);
            await Idle(observer, token);
            var search = Named<TextBox>(observer, "Search history");
            search.Text = "shared history";
            await Idle(observer, token);
            Invoke(observer, "Select history");
            await Idle(observer, token);
            Invoke(observer, visits[0].Title);
            await Idle(observer, token);
            var historyScroll = Scroller(observer, "History visits");
            historyScroll.ScrollToVerticalOffset(660);
            await Idle(observer, token);
            var historyOffset = historyScroll.VerticalOffset;
            Check(historyOffset > 0 && HasText(observer, "1 selected"), "The History fixture has a picked visit and a scrolled list.");

            editor = Open(due);
            editor.Library.ImportHistory([recentVisit]);
            await Idle(observer, token);
            Check(ReferenceEquals(search, Named<TextBox>(observer, "Search history")) && search.Text == "shared history" &&
                HasText(observer, "1 selected") && Math.Abs(historyScroll.VerticalOffset - historyOffset) < 1,
                "A visit added from another window preserves the History filter, selection and scroll offset.");
            Invoke(observer, "Cancel history selection");
            await Idle(observer, token);
            Check(HasText(observer, "101 pages"), "The already-open History lists the other window's new visit.");

            observer.ShowArchive();
            await Idle(observer, token);
            var archiveSearch = Named<TextBox>(observer, "Search the tabs Search closed");
            archiveSearch.Text = "shared archive";
            await Idle(observer, token);
            var archiveScroll = Scroller(observer, "Archived tabs list");
            archiveScroll.ScrollToVerticalOffset(660);
            await Idle(observer, token);
            var archiveOffset = archiveScroll.VerticalOffset;
            Check(archiveOffset > 0, "The Archive fixture has a scrolled list.");

            await editor.CloseLeftAlone(now);
            await WaitForText(observer, "81 tabs");
            Check(ReferenceEquals(archiveSearch, Named<TextBox>(observer, "Search the tabs Search closed")) &&
                archiveSearch.Text == "shared archive" && Math.Abs(archiveScroll.VerticalOffset - archiveOffset) < 1,
                "An automatically archived tab appears in another window's open Archive without resetting its filter or scroll.");

            editor.ShowClearHistory();
            await Idle(editor, token);
            var editorSearch = Named<TextBox>(editor, "Search history");
            editorSearch.Text = "shared history";
            var range = Named<ComboBox>(editor, "Clear history time range");
            Check(range.SelectedIndex == (int)HistorySpan.All && Named<Button>(editor, "Sign out of everything").IsVisible &&
                Named<Button>(editor, "Clear cache").IsVisible && Named<Button>(editor, "Back to history").IsVisible,
                "History opens with the release's inline History, sign-out and cache controls.");
            Invoke(editor, "Back to history");
            await Idle(editor, token);
            Check(editorSearch.Text == "shared history" && HasText(editor, "101 pages"), "Back keeps the History search and its visits.");
            Invoke(editor, "Clear history");
            await Idle(editor, token);
            range.SelectedIndex = (int)HistorySpan.LastHour;
            Invoke(editor, "Confirm clear history");
            await WaitForText(observer, "80 tabs");
            Check(editorSearch.Text == "shared history" && HasText(editor, "100 pages") &&
                library.History.SequenceEqual(visits) && library.ArchivedTabs.SequenceEqual(archived) &&
                otherLibrary.History.SequenceEqual([recentVisit]) && otherLibrary.ArchivedTabs.SequenceEqual([otherArchived]),
                "Clearing the past hour removes the visit and archived tab from the current profile and refreshes the other window.");

            editor.ShowArchive();
            await Idle(editor, token);
            Invoke(editor, "Clear archived tabs");
            await WaitForText(observer, "0 tabs");
            Check(archiveSearch.Text == "shared archive" && HasText(observer, "Nothing matches.") &&
                otherLibrary.ArchivedTabs.SequenceEqual([otherArchived]),
                "Clearing Archive in one window leaves the other window's filter and other profiles intact.");
        }
        finally
        {
            if (editor is { IsClosed: false }) editor.CloseRequested();
            if (observer is { IsClosed: false }) observer.CloseRequested();
            app.ClearHistory(profile);
            app.ClearHistory(otherProfile);
            (prefs.SaveHistory, prefs.CloseAfterHours, prefs.MirrorsTabs) = saved;
        }

        BrowserWindow Open(Tab? parked = null)
        {
            var home = new Tab();
            var space = new Workspace { Profile = profile, ActiveId = home.Id, Tabs = [home] };
            if (parked != null) space.Tabs.Add(parked);
            return app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 900, Height = 820 });
        }

        static T Named<T>(BrowserWindow window, string name) where T : FrameworkElement => VisualChildren(window).OfType<T>()
            .Single(element => element.IsVisible && AutomationProperties.GetName(element) == name);

        static ScrollViewer Scroller(BrowserWindow window, string name) =>
            VisualChildren(Named<ItemsControl>(window, name)).OfType<ScrollViewer>().Single();

        static TextBlock? FindText(BrowserWindow window, string text) => VisualChildren(window).OfType<TextBlock>()
            .FirstOrDefault(element => element.IsVisible && element.Text == text);

        static bool HasText(BrowserWindow window, string text) => FindText(window, text) != null;

        async Task WaitForText(BrowserWindow window, string text)
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(4));
            await Poll(() => FindText(window, text), timeout.Token, $"History refresh did not show '{text}'.");
            await Idle(window, timeout.Token);
        }
    }
}
