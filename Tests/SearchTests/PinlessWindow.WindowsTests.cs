namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExercisePinlessWindow(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.TabsOutPinless, prefs.Layout, prefs.ShowsTabShortcuts, prefs.SpacesOnControl,
            prefs.TabKeyPins, prefs.HideSidebarUntilHover);
        prefs.TabsOutPinless = prefs.ShowsTabShortcuts = true;
        prefs.SpacesOnControl = prefs.HideSidebarUntilHover = false;
        prefs.TabKeyPins = TabKeyPins.All;
        var pin = new Tab { Url = origin + "/pinless-home" };
        pin.SetPin(true);
        var loose = new Tab { Url = origin + "/pinless-tab" };
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [pin, loose], ActiveId = loose.Id };
        var source = app.OpenWindow(new WindowSession { Spaces = [space] }, show: false);
        BrowserWindow? moved = null;
        static void Present(BrowserWindow window)
        {
            window.WindowStartupLocation = WindowStartupLocation.Manual;
            window.Left = window.Top = -30000;
            window.ShowInTaskbar = window.ShowActivated = false;
            window.Show();
        }
        try
        {
            Present(source);
            var original = source.GetPage(loose);
            await WaitFor(original, "/pinless-tab", token);
            var controller = original.Core!;
            await original.Execute("window.survivesTheMove = 123");
            source.Library.SharedPins.Add(new("Shared", origin + "/pinless-shared"));
            source.Select(pin);
            var pinnedPage = source.GetPage(pin);
            await WaitFor(pinnedPage, "/pinless-home", token);
            foreach (var layout in new[] { TabLayout.Sidebar, TabLayout.AcrossTop })
            {
                prefs.Layout = layout;
                source.TogglePinless();
                await Idle(source, token);
                var targets = source.ShortcutNumbers(ModifierKeys.Control);
                Check(source.Capture().Pinless && source.Active == loose && targets.Count == 1 && targets[loose.Id] == 1,
                    "Hiding pins skips both a live pin and a shared pin in the number keys.");
                Check(!app.VisibleTabs(space.Profile).Any(item => item.Tab == pin),
                    "The launcher cannot reveal a hidden pin.");
                source.TogglePinless();
                source.Select(pin);
                Check(source.GetPage(pin) == pinnedPage && source.ShortcutNumbers(ModifierKeys.Control).Count == 3,
                    "Restoring pins keeps the original WebView2 controller and number order.");
            }
            source.Select(loose);
            moved = source.MoveToWindow(loose, show: false) ?? throw new InvalidOperationException("Tab move was refused.");
            Present(moved);
            await Idle(moved, token);
            Check(moved.Capture().Pinless && !source.Capture().Pinless && moved.Active == loose && source.Active == pin,
                "The moved tab gets its own choice without changing the source window.");
            Check(moved.GetPage(loose).Core == controller && !source.HasLivePage(loose) &&
                await original.Execute("window.survivesTheMove") == "123",
                "Moving the tab keeps its live page and script state.");
            await original.Execute("document.title = 'Moved document'");
            for (var n = 0; n < 100 && !moved.Title.Contains("Moved document"); n++) await Task.Delay(20, token);
            Check(moved.Title.Contains("Moved document") && !source.Title.Contains("Moved document"),
                "WebView2 notifications move with the tab.");
            prefs.TabsOutPinless = false;
            moved.TogglePinless();
            Check(!moved.Capture().Pinless, "Show Pins remains available after disabling the preference.");
        }
        finally
        {
            moved?.CloseRequested();
            source.CloseRequested();
            (prefs.TabsOutPinless, prefs.Layout, prefs.ShowsTabShortcuts, prefs.SpacesOnControl,
                prefs.TabKeyPins, prefs.HideSidebarUntilHover) = before;
        }
    }
}
