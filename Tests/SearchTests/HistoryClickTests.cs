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
            Check(Find(first.Title) != null && Find("Export History") != null && Find("Import History") != null,
                "The profile's history panel shows its pages and import/export controls.");
            window.FollowHistory(first, ModifierKeys.Control);
            await Idle(window, token);
            Check(space.Tabs.Count == 2 && window.Active == tab && space.Tabs.Any(item => item.Url == first.Url) &&
                Find(first.Title) != null, "Ctrl-click opens a background page without leaving History.");
            window.FollowHistory(last, ModifierKeys.Control | ModifierKeys.Shift);
            await Idle(window, token);
            Check(space.Tabs.Count == 3 && window.Active?.Url == last.Url && Find(first.Title) == null,
                "Ctrl+Shift-click opens a foreground page.");
            var active = window.Active!;
            window.ShowLibrary(LibraryPage.History);
            await Idle(window, token);
            Invoke(window, old.Title);
            await Idle(window, token);
            Check(space.Tabs.Count == 3 && active == window.Active && window.Active?.Url == old.Url && Find(first.Title) == null,
                "A plain History click replaces the current page.");
            await WaitFor(window.GetPage(active), "/history-old", token);

            window.ShowLibrary(LibraryPage.History);
            await Idle(window, token);
            Invoke(window, "Select history");
            await Idle(window, token);
            Invoke(window, last.Title);
            await Idle(window, token);
            Invoke(window, "Remove selected history");
            await Idle(window, token);
            Check(library.History.Count == 2 && !library.History.Contains(last) && window.Active == active,
                "Selecting a history row and removing it keeps the page in front.");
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
