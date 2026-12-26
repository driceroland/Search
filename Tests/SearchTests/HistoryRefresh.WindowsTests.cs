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
        BrowserWindow? restored = null;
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

            var closedPage = editor.OpenTab(origin + "/live-history-closed");
            closedPage.Name = "Recently closed fixture page";
            var accepted = editor.RunShortcut(Key.W, ModifierKeys.Control);
            await Idle(editor, token);
            Check(accepted && !editor.IsClosed && editor.Active != closedPage,
                "Closing a named tab creates a recent close in this window.");
            app.RecentlyClosedWindows.Remember(ClosedSession(profile, 2), profile, now.AddDays(-2));
            app.RecentlyClosedWindows.Remember(ClosedSession(profile, 1), profile, now);
            app.RecentlyClosedWindows.Remember(ClosedSession(otherProfile, 3), otherProfile, now);
            editor.ShowClearHistory();
            await Idle(editor, token);
            Named<Expander>(editor, "Recently Closed").IsExpanded = true;
            await Idle(editor, token);
            Check(HasButton(editor, "Reopen " + closedPage.Name) && HasButton(editor, "Reopen Multiple Tabs (1)") &&
                HasButton(editor, "Reopen Multiple Tabs (2)") && !HasButton(editor, "Reopen Multiple Tabs (3)"),
                "Recently Closed shows this window's named tab and this profile's saved windows.");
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
            CheckActionPill(Named<Button>(editor, "Clear cache"));
            CheckActionPill(Named<Button>(editor, "Confirm clear history"));
            Invoke(editor, "Confirm clear history");
            await WaitForText(observer, "80 tabs");
            using (var redraw = CancellationTokenSource.CreateLinkedTokenSource(token))
            {
                redraw.CancelAfter(TimeSpan.FromSeconds(4));
                await Poll(() => !HasButton(editor, "Reopen Multiple Tabs (1)") ? editor : null, redraw.Token,
                    "Recently Closed still showed the erased window.");
            }
            Check(editorSearch.Text == "shared history" && HasText(editor, "100 pages") &&
                library.History.SequenceEqual(visits) && library.ArchivedTabs.SequenceEqual(archived) &&
                otherLibrary.History.SequenceEqual([recentVisit]) && otherLibrary.ArchivedTabs.SequenceEqual([otherArchived]) &&
                !HasButton(editor, "Reopen " + closedPage.Name) && !HasButton(editor, "Reopen Multiple Tabs (1)") &&
                HasButton(editor, "Reopen Multiple Tabs (2)") && app.RecentlyClosedWindows.All(otherProfile).Single().TabCount == 3,
                "Clearing the past hour removes visits, archived tabs and recently closed tabs and windows in this profile and refreshes the other window.");

            Invoke(editor, "Reopen Multiple Tabs (2)");
            await Idle(editor, token);
            restored = app.NextRegularWindow(profile);
            Check(restored != null && restored != editor && restored != observer && restored.SpaceRows.Single().Tabs.Count == 2 &&
                restored.SpaceRows.Single().Tabs.Count(tab => tab.IsPin) == 1 && !app.RecentlyClosedWindows.All(profile).Any(),
                "Reopening an older window brings it forward with its pin intact and consumes its Recently Closed entry.");
            restored!.CloseRequested();
            editor.Activate();

            editor.ShowArchive();
            await Idle(editor, token);
            Invoke(editor, "Clear archived tabs");
            await WaitForText(observer, "0 tabs");
            Check(archiveSearch.Text == "shared archive" && HasText(observer, "Nothing matches.") &&
                otherLibrary.ArchivedTabs.SequenceEqual([otherArchived]),
                "Clearing Archive in one window leaves the other window's filter and other profiles intact.");
            await ExerciseSpaceHistory(app, origin, token);
        }
        finally
        {
            if (restored is { IsClosed: false } && restored != editor && restored != observer) restored.CloseRequested();
            if (editor is { IsClosed: false }) editor.CloseRequested();
            if (observer is { IsClosed: false }) observer.CloseRequested();
            app.ClearHistory(profile);
            app.ClearHistory(otherProfile);
            (prefs.SaveHistory, prefs.CloseAfterHours, prefs.MirrorsTabs) = saved;
        }

        WindowSession ClosedSession(string owner, int count)
        {
            var tabs = Enumerable.Range(0, count).Select(index => new Tab { Url = origin + "/closed-window-" + index }).ToList();
            tabs[0].SetPin(true);
            var space = new Workspace { Profile = owner, ActiveId = tabs[0].Id, Tabs = tabs };
            return new WindowSession { SpaceId = space.Id, Spaces = [space] };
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

        static bool HasButton(BrowserWindow window, string name) => VisualChildren(window).OfType<Button>()
            .Any(button => button.IsVisible && AutomationProperties.GetName(button) == name);

        async Task WaitForText(BrowserWindow window, string text)
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(4));
            await Poll(() => FindText(window, text), timeout.Token, $"History refresh did not show '{text}'.");
            await Idle(window, timeout.Token);
        }
    }

    private static async Task ExerciseSpaceHistory(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Space history uses isolated profiles and a loopback origin.");
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(35));
        token = limit.Token;
        var prefs = app.Prefs;
        var saved = (prefs.SaveHistory, prefs.UsesSpaces, prefs.MirrorsTabs, prefs.PrivateTabsInSeparateWindow);
        prefs.SaveHistory = prefs.UsesSpaces = true;
        prefs.MirrorsTabs = prefs.PrivateTabsInSeparateWindow = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var shared = new Workspace { Profile = profile, Name = "Shared home" };
        var alsoShared = new Workspace { Profile = profile, Name = "Shared second" };
        var apart = new Workspace { Profile = profile, Name = "Independent", SeparateSignIns = true };
        var window = app.OpenWindow(new WindowSession { SpaceId = shared.Id, Spaces = [shared, alsoShared, apart] });
        var sharedPage = origin + "/space-history-shared";
        var independentPage = origin + "/space-history-independent";
        var privatePage = origin + "/space-history-private";
        try
        {
            await Open(sharedPage);
            Check(Contains(app.VisitLibrary(shared), sharedPage) && Contains(app.VisitLibrary(alsoShared), sharedPage) &&
                !Contains(app.VisitLibrary(apart), sharedPage), "The two signed-in spaces share one set of visits.");
            window.ChangeSpace(apart);
            await Open(independentPage);
            await Open(privatePage, isPrivate: true);
            Check(Contains(app.VisitLibrary(apart), independentPage) && !Contains(app.VisitLibrary(shared), independentPage) &&
                !Contains(app.VisitLibrary(apart), privatePage) && !Contains(app.VisitLibrary(shared), privatePage),
                "Only the independent space records its visit and private browsing records no visit.");

            var historyTab = window.OpenTab(Address.History);
            await Idle(window, token);
            var historySearch = HistorySearch();
            historySearch.Text = "space-history-independent";
            await Idle(window, token);
            Check(HistoryCount("1 page"), "History shows the independent visit in its own space.");
            apart.Tabs.Remove(historyTab);
            alsoShared.Tabs.Add(historyTab);
            window.ChangeSpace(alsoShared);
            window.Select(historyTab);
            await Idle(window, token);
            HistorySearch().Text = "space-history-independent";
            await Idle(window, token);
            Check(HistoryCount("Nothing matches."), "A History tab moved to the shared space no longer shows independent visits.");
            window.ChangeSpace(apart);

            var library = app.Library(profile);
            var now = DateTimeOffset.UtcNow;
            var archived = new Archived(Guid.NewGuid(), sharedPage, "Space history archive", now);
            library.ArchivedTabs = [archived];
            app.RecentlyClosedWindows.Remember(new WindowSession
            {
                Spaces = [new Workspace { Profile = profile, Tabs = [new Tab { Url = sharedPage }] }]
            }, profile, now);
            window.ShowClearHistory();
            await Idle(window, token);
            var scope = VisualChildren(window).OfType<ComboBox>().Single(box =>
                box.IsVisible && AutomationProperties.GetName(box) == "Clear history scope");
            Check(scope.Items.Count == 3 && scope.SelectedIndex == 0,
                "History offers All Spaces, the group sharing sign-ins, and the independent space.");
            scope.SelectedIndex = 2;
            Invoke(window, "Confirm clear history");
            await Idle(window, token);
            Check(!app.VisitLibrary(apart).History.Any() && Contains(library, sharedPage) &&
                library.ArchivedTabs.SequenceEqual([archived]) && app.RecentlyClosedWindows.All(profile).Count() == 1,
                "Clearing the independent space keeps the shared history and profile-level Archive and Recently Closed.");

            app.VisitLibrary(apart).ImportHistory([new Visit("Independent again", independentPage, now)]);
            window.ShowClearHistory();
            await Idle(window, token);
            Check(scope.SelectedIndex == 0, "The clear scope returns to All Spaces after confirmation.");
            scope.SelectedIndex = 1;
            Invoke(window, "Confirm clear history");
            await Idle(window, token);
            Check(!library.History.Any() && Contains(app.VisitLibrary(apart), independentPage) &&
                library.ArchivedTabs.SequenceEqual([archived]) && app.RecentlyClosedWindows.All(profile).Count() == 1,
                "Clearing the shared group keeps the independent history and profile-level Archive and Recently Closed.");

            window.ShowClearHistory();
            await Idle(window, token);
            Invoke(window, "Confirm clear history");
            await Idle(window, token);
            Check(!library.HistoryAcrossSpaces().Any() && !library.ArchivedTabs.Any() && !app.RecentlyClosedWindows.All(profile).Any(),
                "Clearing All Spaces clears the profile history, Archive and Recently Closed.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.SaveHistory, prefs.UsesSpaces, prefs.MirrorsTabs, prefs.PrivateTabsInSeparateWindow) = saved;
        }

        async Task Open(string url, bool isPrivate = false)
        {
            var page = window.GetPage(window.OpenTab(url, isPrivate: isPrivate));
            await WaitFor(page, new Uri(url).AbsolutePath, token);
            await Idle(window, token);
        }

        static bool Contains(Library library, string url) => library.History.Any(visit => visit.Url == url);

        TextBox HistorySearch() => VisualChildren(window).OfType<TextBox>().Single(text =>
            text.IsVisible && AutomationProperties.GetName(text) == "Search history");

        bool HistoryCount(string text) => VisualChildren(window).OfType<TextBlock>()
            .Any(label => label.IsVisible && label.Text == text);
    }
}
