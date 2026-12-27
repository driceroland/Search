namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabReadingProgress(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.ShowsReading);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.HideSidebarUntilHover = false;
        prefs.InstantMotion = true;
        prefs.ShowsReading = false;
        var tab = new Tab { Name = "Reading progress fixture", Url = origin + "/reading" };
        var space = new Workspace { Tabs = [tab], ActiveId = tab.Id, Profile = "Reading-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730, SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            var page = window.GetPage(tab);
            await WaitFor(page, "/reading", token);
            await Idle(window, token);
            TabReadingFill Fill() => VisualChildren(window).OfType<TabReadingFill>().Single(item => item.IsVisible);

            Check(!VisualChildren(window).OfType<TabReadingFill>().Any(), "Reading progress starts off.");
            prefs.ShowsReading = true;
            window.RefreshPreferences();
            await Idle(window, token);
            var fill = Fill();
            await page.Execute("""
                document.documentElement.style.overflowAnchor = 'none';
                document.body.style.cssText = 'height: 3000px; margin: 0';
                const root = document.scrollingElement;
                window.scrollTo(0, (root.scrollHeight - root.clientHeight) / 2);
                """);
            await WaitForProgress(.5);
            Check(ReferenceEquals(fill, Fill()) && !fill.IsHitTestVisible && fill.ActualWidth > 100,
                "The sidebar reading fill updates in its existing row and leaves the tab clickable.");

            await page.Execute("document.body.style.height = '5000px'");
            var fraction = await page.Execute("scrollY / (document.scrollingElement.scrollHeight - document.scrollingElement.clientHeight)");
            var expected = System.Text.Json.JsonSerializer.Deserialize<double>(fraction!);
            Check(expected is > 0 and < .45, "Growing the page changes the reading percentage.");
            await WaitForProgress(expected);

            prefs.ShowsReading = false;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!VisualChildren(window).OfType<TabReadingFill>().Any() && page.ReadingProgress == 0,
                "Disabling reading progress clears the current tab on an already loaded page.");
            prefs.ShowsReading = true;
            prefs.Layout = TabLayout.AcrossTop;
            window.RefreshPreferences();
            await Idle(window, token);
            await WaitForProgress(expected);
            Check(!ReferenceEquals(fill, Fill()), "The active top tab picks up the same progress after changing layout.");

            window.Navigate(origin + "/reading-next");
            await WaitFor(page, "/reading-next", token);
            await WaitForProgress(0);

            async Task WaitForProgress(double expected)
            {
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
                limit.CancelAfter(TimeSpan.FromSeconds(6));
                try
                {
                    while (Math.Abs(page.ReadingProgress - expected) > .01 ||
                        VisualChildren(window).OfType<TabReadingFill>().All(item =>
                            !item.IsVisible || Math.Abs(item.Fraction - expected) > .01))
                        await Task.Delay(25, limit.Token);
                }
                catch (OperationCanceledException) when (!token.IsCancellationRequested)
                {
                    throw new InvalidOperationException($"Expected reading progress {expected:P0}. The page reported {page.ReadingProgress:P0}.");
                }
            }
        }
        finally
        {
            window.Close();
            (prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.ShowsReading) = before;
        }
    }
}
