using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePageZoom(BrowserWindow first, TabPage regular, App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("The zoom fixture only uses local pages.");
        var prefs = app.Prefs;
        var saved = (prefs.DefaultZoom, prefs.PageZoomByHost, prefs.Shortcuts, prefs.PrivateTabsInSeparateWindow);
        prefs.DefaultZoom = 1;
        prefs.PageZoomByHost = [];
        prefs.Shortcuts = [];
        prefs.PrivateTabsInSeparateWindow = false;
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
        var host = new Uri(origin).IdnHost;
        static bool Near(double a, double b) => Math.Abs(a - b) < .005;
        async Task Shortcut(Key key, ModifierKeys modifiers = ModifierKeys.Control)
        {
            Check(window.RunShortcut(key, modifiers), "The page zoom shortcut is recognized for " + key);
            await Idle(window, token);
        }

        try
        {
            var tab = window.OpenTab(origin + "/zoom-one");
            var page = window.GetPage(tab);
            await WaitFor(page, "/zoom-one", token);
            window.OpenSettings();
            await Idle(window, token);
            var own = window.Active!;
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            settings.SwitchTo("Browsing");
            await Idle(window, token);
            window.ExecuteCommand("zoomIn");
            var pane = VisualChildren(window).OfType<Border>().Single(item => item.Child == settings);
            Check(Near(own.Zoom ?? 0, 1.1) && Near(pane.LayoutTransform.Value.M11, 1.1) && !window.HasLivePage(own),
                "Settings grows without creating a WebView2 or changing a website.");
            window.ExecuteCommand("zoomOut");
            Check(Near(own.Zoom ?? 0, 1), "Zooming back works on Search's own pages.");
            window.ExecuteCommand("zoomIn");
            window.ExecuteCommand("zoomReset");
            Check(Near(own.Zoom ?? 0, 1) && !window.HasLivePage(own) && prefs.PageZoomByHost.Count == 0,
                "Actual Size resets only the native page.");
            var increase = VisualChildren(settings).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Increase default page zoom");
            increase.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(Near(prefs.DefaultZoom, 1.05) && Near(page.PageScale, 1.05) && Near(regular.PageScale, 1.05),
                "The setting updates already-built tabs across windows, including a tab behind Settings.");

            window.Select(tab);
            await Idle(window, token);
            await Shortcut(Key.OemPlus, ModifierKeys.Control | ModifierKeys.Shift);
            Check(Near(page.PageScale, 1.05 * 1.1) && Near(prefs.PageZoomByHost[host], page.PageScale),
                "Ctrl+Plus stores the actual WebView2 scale for the host.");
            await Shortcut(Key.Subtract);
            Check(Near(page.PageScale, 1.05) && !prefs.PageZoomByHost.ContainsKey(host), "Subtracting back to default removes the override.");
            await Shortcut(Key.Add);
            await Shortcut(Key.NumPad0);
            Check(Near(page.PageScale, 1.05) && !prefs.PageZoomByHost.ContainsKey(host), "Keypad zero resets to the configured default.");
            prefs.Shortcuts["zoomIn"] = "";
            Check(!window.RunShortcut(Key.Add, ModifierKeys.Control), "Unbinding Zoom In also disables its keypad alias.");
            prefs.Shortcuts.Remove("zoomIn");
            await Shortcut(Key.OemPlus);
            await Shortcut(Key.D0);
            Check(Near(page.PageScale, 1.05), "Ctrl+= and Ctrl+0 use the same commands as the keypad.");

            window.ExecuteCommand("site");
            await Idle(window, token);
            // ButtonAutomationPeer posts its click to the WPF dispatcher.
            Invoke(window, "Zoom in");
            await Idle(window, token);
            Check(Near(page.PageScale, 1.05 * 1.1),
                $"The site card controls the WebView2 page. Expected 1.155, got {page.PageScale}.");
            Invoke(window, "Actual Size (105%)");
            await Idle(window, token);
            Check(Near(page.PageScale, 1.05) && prefs.PageZoomByHost.Count == 0,
                $"The site card's percentage resets to the named default. Expected 1.05, got {page.PageScale}.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            page.SetZoom(1.25);
            prefs.DefaultZoom = .9;
            window.RefreshPreferences();
            Check(Near(page.PageScale, 1.25), "Changing the default leaves the site's explicit scale alone.");
            window.PeekLink(page, new Uri(origin + "/zoom-peek"));
            var peek = window.FrontPeek!;
            await WaitFor(peek, "/zoom-peek", token);
            Check(Near(peek.PageScale, 1.25), "A new peek uses its site's saved zoom.");
            window.ExecuteCommand("zoomOut");
            Check(Near(peek.PageScale, 1.25 / 1.1) && Near(page.PageScale, 1.25), "Zoom acts on the front peek and leaves the opener alone.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(window.FrontPeek == null, "The zoomed peek closes normally.");

            var other = origin.Replace("127.0.0.1", "localhost", StringComparison.Ordinal);
            page.Navigate(new Uri(other + "/zoom-other"));
            await WaitFor(page, "/zoom-other", token);
            Check(Near(page.PageScale, .9), "The preceding host's scale does not leak into a new origin.");
            page.Navigate(new Uri(origin + "/zoom-back"));
            await WaitFor(page, "/zoom-back", token);
            Check(Near(page.PageScale, 1.25 / 1.1), "Returning to the site picks up its latest choice.");
            var secret = window.OpenTab(origin + "/zoom-private", isPrivate: true);
            var privatePage = window.GetPage(secret);
            await WaitFor(privatePage, "/zoom-private", token);
            privatePage.SetZoom(2);
            window.RefreshPreferences();
            Check(Near(privatePage.PageScale, 2) && Near(prefs.PageZoomByHost[host], 1.25 / 1.1),
                "A private zoom is local to the document and survives unrelated settings changes.");
            privatePage.Navigate(new Uri(other + "/zoom-private-other"));
            await WaitFor(privatePage, "/zoom-private-other", token);
            Check(Near(privatePage.PageScale, .9), "A private tab drops the previous site's temporary zoom on navigation.");

            window.Select(tab);
            await Idle(window, token);
            await ExerciseFrameZoom(page, token);
        }
        finally
        {
            (prefs.DefaultZoom, prefs.PageZoomByHost, prefs.Shortcuts, prefs.PrivateTabsInSeparateWindow) = saved;
            if (!window.IsClosed) window.CloseRequested();
            first.RefreshPreferences();
            first.Select(regular.Tab);
            await Idle(first, token);
        }
    }
}
