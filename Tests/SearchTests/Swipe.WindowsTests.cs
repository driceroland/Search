namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseSwipe(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Swipe smoke uses a test profile and a loopback fixture.");
        var prefs = app.Prefs;
        var before = (prefs.SwipeBackCloses, prefs.SwipeTaps, prefs.CloseToPreviousTab, prefs.NewTabPosition);
        prefs.SwipeBackCloses = true;
        prefs.SwipeTaps = prefs.CloseToPreviousTab = false;
        prefs.NewTabPosition = NewTabPlacement.End;
        var space = new Workspace { Profile = "Swipe-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        try
        {
            var a = window.Active!;
            window.Navigate(origin + "/swipe-a");
            var b = window.OpenTab(origin + "/swipe-b");
            var link = window.OpenPageLink(b, new Uri(origin + "/swipe-link"), foreground: true, controlClick: false);
            var page = window.GetPage(link);
            await WaitFor(page, "/swipe-link", token);
            Check(page.SwipeDestination(back: true) == SwipeAction.CloseTab,
                "A link-opened tab with no previous page can close on a Back swipe.");
            page.Back();
            Check(space.Tabs.Contains(link) && window.Active == link,
                "The explicit Back command on the first page leaves a link-opened tab open.");

            prefs.SwipeBackCloses = false;
            Check(page.SwipeDestination(back: true) == SwipeAction.None, "Turning off swipe close reaches an open tab.");
            prefs.SwipeBackCloses = true;
            link.SetPin(true);
            Check(page.SwipeDestination(back: true) == SwipeAction.None, "A pin cannot close from a swipe.");
            link.SetPin(false);

            page.Navigate(new Uri(origin + "/swipe-second"));
            await WaitFor(page, "/swipe-second", token);
            Check(page.SwipeDestination(back: true) == SwipeAction.Back, "History takes precedence over closing the tab.");
            page.Navigate(new Uri(origin + "/swipe-third"));
            await WaitFor(page, "/swipe-third", token);
            var history = await page.ReadSwipeHistory(back: true);
            Check(history.Select(entry => new Uri(entry.Url).AbsolutePath).SequenceEqual(new[] { "/swipe-link", "/swipe-second" }),
                "Held Back offers the current WebView2 history in order.");
            await page.GoToSwipeHistory(history[0]);
            await WaitFor(page, "/swipe-link", token);
            Check(page.SwipeDestination(back: false) == SwipeAction.Forward,
                "Selecting a history entry retains the WebView2 forward list.");

            await page.Execute("""
                const box = document.createElement('div');
                box.style = 'position:fixed;left:8px;top:8px;width:180px;height:80px;overflow-x:auto;z-index:10000';
                const wide = document.createElement('div');
                wide.style = 'width:1400px;height:30px';
                box.append(wide);
                document.body.append(box);
                true;
                """);
            Check(await page.SwipePageClaimed(new Point(25, 30), back: false), "A horizontal scroll box keeps its scroll direction.");
            Check(!await page.SwipePageClaimed(new Point(25, 30), back: true), "A resting left edge allows a Back swipe.");
            await page.Execute("document.elementFromPoint(25, 30).closest('div[style*=overflow]').scrollLeft = 100;");
            Check(await page.SwipePageClaimed(new Point(25, 30), back: true), "A scrolled box keeps the Back direction to return to its start.");
            Check(page.Core?.Settings.IsPinchZoomEnabled == true, "WebView2 can still pinch to zoom.");

            window.Select(a);
            window.Select(link);
            a.LastUsed = DateTimeOffset.UtcNow - TimeSpan.FromMinutes(1);
            b.LastUsed = a.LastUsed - TimeSpan.FromMinutes(1);
            page.CommitSwipe(back: true);
            Check(!space.Tabs.Contains(link) && window.Active == a, "Swipe close returns to the last viewed tab.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.SwipeBackCloses, prefs.SwipeTaps, prefs.CloseToPreviousTab, prefs.NewTabPosition) = before;
        }
    }
}
