using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static void ExerciseReloadTargets()
    {
        var front = new Tab { Url = "https://example.test/front" };
        var blank = new Tab();
        var other = new Tab { Url = "https://example.test/other" };
        var space = new Workspace { Tabs = [front, blank, other], ActiveId = front.Id };
        var browser = new Browser(new WindowSession { Spaces = [space], SpaceId = space.Id }, new Preferences());
        Check(browser.ReloadTargets().SequenceEqual([front]), "An empty selection reloads the active tab.");
        browser.ExtendSelection(other, range: true);
        Check(browser.ReloadTargets().SequenceEqual([front, blank, other]) &&
            browser.ReloadTargets(fromOrigin: true).SequenceEqual([front]),
            "Normal reload uses the picked tabs in row order and From Origin uses the active tab.");
        browser.ExtendSelection(front, range: false);
        Check(browser.ReloadTargets().SequenceEqual([blank, other]), "Reload excludes an unpicked active tab.");
        browser.Selection.Clear();
        browser.Selection.Add(Guid.NewGuid());
        Check(browser.ReloadTargets().SequenceEqual([front]), "A stale selection falls back to the active tab.");
    }

    private static async Task ExerciseNavigationReload(App app, string origin, CancellationToken token)
    {
        ExerciseReloadTargets();
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.HideSidebarUntilHover, prefs.ShowBack,
            prefs.ShowForward, prefs.ShowReload, prefs.PreviewMarkdown, prefs.LazyTabs, prefs.AlwaysShowAddress);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.AlwaysShowAddress = false;
        prefs.ShowBack = prefs.ShowForward = prefs.ShowReload = prefs.PreviewMarkdown = prefs.LazyTabs = true;
        var blank = new Tab();
        var space = new Workspace { ActiveId = blank.Id, Tabs = [blank] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        var notePath = Path.Combine(app.DataPath, "navigation-reload.md");

        Button ButtonNamed(string name) => VisualChildren(window).OfType<Button>().Single(button =>
            button.IsVisible && AutomationProperties.GetName(button) == name);
        Button Reload() => ButtonNamed("Reload (Ctrl+R)");
        MenuItem[] ReloadMenuItems() => Reload().ContextMenu?.Items.OfType<MenuItem>().ToArray() ?? [];
        void MenuReload(string title) => ReloadMenuItems().Single(item => Equals(item.Header, title))
            .RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));

        try
        {
            await Idle(window, token);
            foreach (var tab in new[] { blank, window.OpenTab(Address.History) })
            {
                window.Select(tab, focus: false);
                await Idle(window, token);
                var buttons = new[] { ButtonNamed("Back (Ctrl+[)"), ButtonNamed("Forward (Ctrl+])"), Reload() };
                Check(buttons.All(button => !button.IsEnabled &&
                    button.Opacity == (SystemParameters.HighContrast ? 1 : .5) &&
                    button.Template.FindName("Surface", button) is Border { Opacity: 1 }) &&
                    Reload().ContextMenu == null, "Blank and internal pages dim all navigation buttons and have no reload menu.");
                window.ExecuteCommand("reload");
                window.ExecuteCommand("reloadOrigin");
                Check(!window.HasLivePage(tab), "Reload does not create a WebView2 for a blank or internal page.");
            }

            var first = window.OpenTab(origin + "/reload-first");
            var firstPage = window.GetPage(first);
            var second = window.OpenTab(origin + "/reload-second");
            var secondPage = window.GetPage(second);
            await WaitFor(firstPage, "/reload-first", token);
            await WaitFor(secondPage, "/reload-second", token);
            var unopened = window.OpenTab(origin + "/reload-lazy", foreground: false);
            Check(!window.HasLivePage(unopened), "The background tab starts without a WebView2.");
            window.Select(first, focus: false);
            window.PickNavigationTestTab(second);
            window.PickNavigationTestTab(unopened);
            await Idle(window, token);
            Check(Reload() is { IsEnabled: true, Opacity: 1 } && ReloadMenuItems().Select(item => item.Header).SequenceEqual(
                new object[] { "Reload Page", "Reload Page From Origin" }), "The web reload button offers both commands.");
            await MarkReloadProbe(firstPage);
            await MarkReloadProbe(secondPage);
            MenuReload("Reload Page From Origin");
            await WaitForReloadProbe(firstPage, "/reload-first", token);
            Check(await secondPage.Execute("window.navigationReloadProbe") == "729" && !window.HasLivePage(unopened),
                "From Origin reloads the active tab and leaves the other picks alone.");
            await MarkReloadProbe(firstPage);
            MenuReload("Reload Page");
            await WaitForReloadProbe(firstPage, "/reload-first", token);
            await WaitForReloadProbe(secondPage, "/reload-second", token);
            Check(window.HasLivePage(unopened) && window.Active == first, "Reload Page starts a picked lazy tab in the background.");
            await WaitFor(window.GetPage(unopened), "/reload-lazy", token);

            window.PeekLink(firstPage, new Uri(origin + "/reload-peek"));
            var peek = window.FrontPeek ?? throw new InvalidOperationException("Missing navigation test Peek.");
            await WaitFor(peek, "/reload-peek", token);
            await MarkReloadProbe(firstPage);
            await MarkReloadProbe(secondPage);
            await MarkReloadProbe(peek);
            Check(window.RunShortcut(Key.R, ModifierKeys.Control), "Ctrl+R runs with a foreground Peek.");
            await WaitForReloadProbe(peek, "/reload-peek", token);
            Check(await firstPage.Execute("window.navigationReloadProbe") == "729" &&
                await secondPage.Execute("window.navigationReloadProbe") == "729",
                "The foreground Peek takes priority over picked browser tabs.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            File.WriteAllText(notePath, "# First draft");
            var note = window.OpenTab(new Uri(notePath).AbsoluteUri);
            await WaitForNavigationNote("# First draft");
            Check(!Reload().IsEnabled && Reload().ContextMenu == null, "A native Markdown tab dims toolbar Reload.");
            File.WriteAllText(notePath, "# Shortcut reload");
            Check(window.RunShortcut(Key.R, ModifierKeys.Control), "Ctrl+R runs on native Markdown.");
            await WaitForNavigationNote("# Shortcut reload");
            window.PickNavigationTestTab(first);
            await Idle(window, token);
            Check(Reload().IsEnabled && ReloadMenuItems().Select(item => item.Header).SequenceEqual(new object[] { "Reload Page" }),
                "A picked web tab enables Reload Page while the active Markdown tab has no From Origin menu.");
            File.WriteAllText(notePath, "# Picked reload");
            MenuReload("Reload Page");
            await WaitForNavigationNote("# Picked reload");
            await WaitForReloadProbe(firstPage, "/reload-first", token);
            Check(window.Active == note, "Reloading a mixed selection leaves the Markdown tab in front.");

            window.Select(first, focus: false);
            await CheckStopLoading(firstPage);
        }
        finally
        {
            window.CloseRequested();
            File.Delete(notePath);
            (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.HideSidebarUntilHover, prefs.ShowBack,
                prefs.ShowForward, prefs.ShowReload, prefs.PreviewMarkdown, prefs.LazyTabs, prefs.AlwaysShowAddress) = before;
        }

        async Task WaitForNavigationNote(string expected)
        {
            for (var n = 0; n < 180; n++)
            {
                if (window.CurrentMarkdown is { } view && VisualChildren(view).OfType<TextBox>()
                    .Any(box => AutomationProperties.GetName(box) == "Markdown source" && box.Text == expected))
                {
                    await Idle(window, token);
                    return;
                }
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException("The navigation test note did not display " + expected);
        }

        async Task CheckStopLoading(TabPage page)
        {
            var core = page.Core!;
            var url = origin + "/reload-stop";
            var requested = new TaskCompletionSource<CoreWebView2Deferral>(TaskCreationOptions.RunContinuationsAsynchronously);
            void Hold(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
            {
                if (args.Request.Uri == url) requested.TrySetResult(args.GetDeferral());
            }
            core.AddWebResourceRequestedFilter(url, CoreWebView2WebResourceContext.Document,
                CoreWebView2WebResourceRequestSourceKinds.Document);
            core.WebResourceRequested += Hold;
            CoreWebView2Deferral? hold = null;
            try
            {
                page.Navigate(new Uri(url));
                hold = await requested.Task.WaitAsync(TimeSpan.FromSeconds(8), token);
                await Idle(window, token);
                var stop = ButtonNamed("Stop loading");
                Check(stop is { IsEnabled: true, ContextMenu: null }, "A loading web page offers Stop without a reload menu.");
                stop.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
            }
            finally
            {
                core.WebResourceRequested -= Hold;
                hold?.Complete();
            }
            await WaitFor(page, "/reload-first", token).WaitAsync(TimeSpan.FromSeconds(8), token);
            await Idle(window, token);
            Check(Reload().IsEnabled, "Stopping returns the navigation button to Reload.");
        }
    }

    private static Task<string?> MarkReloadProbe(TabPage page) => page.Execute("window.navigationReloadProbe = 729");

    private static async Task WaitForReloadProbe(TabPage page, string path, CancellationToken token)
    {
        for (var n = 0; n < 180 && await page.Execute("window.navigationReloadProbe === undefined") != "true"; n++)
            await Task.Delay(25, token);
        await WaitFor(page, path, token);
        Check(await page.Execute("window.navigationReloadProbe === undefined") == "true", "Reload replaces the document at " + path);
    }
}

internal sealed partial class BrowserWindow
{
    internal void PickNavigationTestTab(Tab tab)
    {
        browser.ExtendSelection(tab, range: false);
        DrawChrome();
    }
}
