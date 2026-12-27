using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseHistory(App app, string origin, CancellationToken token)
    {
        var before = app.Prefs.SaveHistory;
        app.Prefs.SaveHistory = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var tab = new Tab();
        var space = new Workspace { Profile = profile, ActiveId = tab.Id, Tabs = [tab] };
        var library = app.Library(profile);
        var now = DateTimeOffset.UtcNow;
        var old = new Visit("Old history smoke", origin + "/history-old", now.AddDays(-4));
        var first = new Visit("First history smoke", origin + "/history-one", now.AddMinutes(-8));
        var last = new Visit("Last history smoke", origin + "/history-last", now.AddMinutes(-2));
        library.ImportHistory([old, first, last]);
        library.Downloads.Add(new Download("old", old.Url, "", "Completed", old.At));
        library.Downloads.Add(new Download("new", first.Url, "", "Completed", first.At));
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        Button? Find(string title) => VisualChildren(window).OfType<Button>()
            .FirstOrDefault(button => button.IsVisible && AutomationProperties.GetName(button) == title);
        try
        {
            await Idle(window, token);
            window.ShowLibrary(LibraryPage.History);
            await Idle(window, token);
            var historyTab = window.Active!;
            Check(historyTab != tab && historyTab.Url == Address.History && space.Tabs.Count == 2 &&
                Find(first.Title) != null && Find("Export History") != null && Find("Import History") != null,
                "History opens as one regular internal tab with the profile's pages and import/export controls.");
            Check(window.OpenTab(Address.History) == historyTab && space.Tabs.Count == 2,
                "Opening the internal History address reuses the History tab.");
            window.FollowHistory(first, ModifierKeys.Control);
            await Idle(window, token);
            Check(space.Tabs.Count == 3 && window.Active == historyTab && space.Tabs.Any(item => item.Url == first.Url) &&
                Find(first.Title) != null, "Ctrl-click opens a background page without leaving History.");
            window.FollowHistory(last, ModifierKeys.Control | ModifierKeys.Shift);
            await Idle(window, token);
            Check(space.Tabs.Count == 4 && window.Active?.Url == last.Url && Find(first.Title) == null,
                "Ctrl+Shift-click opens a foreground page.");
            window.ShowLibrary(LibraryPage.History);
            await Idle(window, token);
            var search = VisualChildren(window).OfType<TextBox>()
                .Single(box => box.IsVisible && AutomationProperties.GetName(box) == "Search history");
            search.Text = "history smoke";
            await Idle(window, token);
            PlainInput(() => Find(old.Title)!.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)));
            await Idle(window, token);
            Check(space.Tabs.Count == 4 && historyTab == window.Active && window.Active.Url == old.Url && Find(first.Title) == null,
                "A plain History click opens the page in the History tab itself.");
            var page = window.GetPage(historyTab);
            await WaitFor(page, "/history-old", token);
            await window.StepPage(true, page);
            await Idle(window, token);
            Check(window.Active == historyTab && historyTab.Url == Address.History && window.CanStep(false) &&
                search.IsVisible && search.Text == "history smoke" && Find(first.Title) != null,
                "Back restores the same History tab and filter and offers Forward.");
            await window.StepPage(false, null);
            page = window.GetPage(historyTab);
            await WaitFor(page, "/history-old", token);
            Check(window.Active == historyTab && historyTab.Url == old.Url && window.CanStep(true),
                "Forward restores the visited page in the same tab and offers Back.");
            await window.StepPage(true, page);
            await Idle(window, token);

            Invoke(window, "Select history");
            await Idle(window, token);
            PlainInput(() => Find(last.Title)!.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)));
            await Idle(window, token);
            Invoke(window, "Remove selected history");
            await Idle(window, token);
            Check(library.History.Count == 2 && !library.History.Contains(last) && window.Active == historyTab,
                "Selecting and removing a history row leaves History in front.");
            Invoke(window, "Clear history");
            await Idle(window, token);
            var range = VisualChildren(window).OfType<ComboBox>()
                .Single(box => AutomationProperties.GetName(box) == "Clear history time range");
            Check(range.Items.Count == 8, "Clear History offers seven preset ranges and a custom start.");
            range.SelectedIndex = (int)HistorySpan.LastHour;
            Invoke(window, "Confirm clear history");
            await Idle(window, token);
            Check(library.History.SequenceEqual([old]) && library.Downloads[0].Url == old.Url &&
                library.Downloads[1].Url == "", "Clearing the past hour preserves older visits and download addresses.");
        }
        finally
        {
            app.Prefs.SaveHistory = before;
            window.Close();
            app.ClearHistory(profile);
        }
    }
}
