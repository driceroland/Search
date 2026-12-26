using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseWebPanel(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("Side panel tests require local pages.");

        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.Narrowed, prefs.HideSidebarUntilHover,
            prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.PaneToolbars, prefs.PanelBeside,
            prefs.PanelToolbar, prefs.PrivateTabsInSeparateWindow, prefs.GlobalPrivacyControl);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarOnRight = prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.PaneToolbars = false;
        prefs.PanelBeside = prefs.PanelToolbar = prefs.PrivateTabsInSeparateWindow = false;
        prefs.AlwaysShowAddress = prefs.AddressAbovePage = prefs.GlobalPrivacyControl = true;

        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var firstSpace = new Workspace { Profile = profile };
        var sameProfile = new Workspace { Profile = profile };
        var otherProfile = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession
        {
            Width = 1080, Height = 720, SpaceId = firstSpace.Id, Spaces = [firstSpace, sameProfile, otherProfile]
        });
        var library = window.Library;
        var start = origin + "/side-panel-start";
        var next = origin + "/side-panel-next";
        var popup = origin + "/side-panel-click";

        T? Element<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>()
            .FirstOrDefault(element => element.IsVisible && AutomationProperties.GetAutomationId(element) == id);
        WebView2CompositionControl? Panel() => Element<DockPanel>("WebsiteSidePanel") is { } view
            ? VisualChildren(view).OfType<WebView2CompositionControl>().Single() : null;
        Button Tool(string name) => VisualChildren(window).OfType<Button>().Single(button =>
            button.IsVisible && AutomationProperties.GetName(button) == name);
        async Task Refresh()
        {
            window.RefreshPreferences();
            await Idle(window, token);
        }
        async Task<string> Evaluate(CoreWebView2 core, string expression)
        {
            // ExecuteScriptAsync provides user activation, including when a test runs it.
            var value = await core.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                JsonSerializer.Serialize(new { expression, returnByValue = true, userGesture = false })).WaitAsync(token);
            using var result = JsonDocument.Parse(value);
            return result.RootElement.GetProperty("result").TryGetProperty("value", out var raw) ? raw.GetRawText() : "";
        }
        async Task WaitPanel(string expected)
        {
            for (var n = 0; n < 120; n++)
            {
                if (Panel()?.CoreWebView2 is { } core && core.Source == expected &&
                    await Evaluate(core, "Boolean(document.body)") == "true") return;
                await Task.Delay(35, token);
            }
            throw new InvalidOperationException("The Side Panel did not load " + expected);
        }

        try
        {
            var tab = window.OpenTab(start);
            var normal = window.GetPage(tab);
            await WaitFor(normal, "/side-panel-start", token);
            await normal.Execute("document.cookie='sidePanelProfile=1; Path=/'");
            var count = window.CurrentTabs.Count();

            window.WebPanelCommands().Single(item => item.Item1 == "Keep This Page in Side Panel").Item2!();
            Check(library.OwnPanelSites.Single().Url == start, "Keep This Page saves the website in the current profile.");
            Check(!window.WebPanelCommands().Any(item => item.Item1 == "Keep This Page in Side Panel"),
                "A saved website can only appear once in the Side Panel menu.");

            window.ShowWebPanel(tab);
            await WaitPanel(start);
            var panel = Panel()!;
            var web = panel.CoreWebView2!;
            Check(web.Profile.ProfileName == profile && !web.Profile.IsInPrivateModeEnabled &&
                (await Evaluate(web, "document.cookie")).Contains("sidePanelProfile=1"),
                "The panel signs in using the current regular profile.");
            Check(await Evaluate(web, "navigator.globalPrivacyControl === true") == "true" &&
                !web.Settings.AreHostObjectsAllowed && !web.Settings.IsWebMessageEnabled,
                "The panel sends the privacy signal and has no access to the browser host.");
            Check(window.Active == tab && window.CurrentTabs.Count() == count &&
                window.Capture().Spaces.SelectMany(space => space.Tabs).Count(item => item.Url == start) == 1,
                "Opening the panel keeps the foreground tab and session tab list.");

            var originalTop = Element<DockPanel>("WebsiteSidePanel")!.TranslatePoint(new Point(), window).Y;
            prefs.PanelBeside = true;
            await Refresh();
            Check(Element<DockPanel>("WebsiteSidePanel")!.TranslatePoint(new Point(), window).Y < originalTop &&
                Element<DockPanel>("WebsiteSidePanelHeading") != null && Element<TextBox>("WebsiteSidePanelAddress") == null,
                "The panel reaches the top of the page's toolbar and initially uses its heading.");
            prefs.PanelToolbar = true;
            await Refresh();
            var toolbar = Element<DockPanel>("WebsiteSidePanelToolbar")!;
            var main = Element<Border>("PageToolbar")!;
            Check(Math.Abs(main.TranslatePoint(new Point(), window).Y - toolbar.TranslatePoint(new Point(), window).Y) <= 1,
                "The panel navigation toolbar aligns with the page toolbar.");

            var field = Element<TextBox>("WebsiteSidePanelAddress")!;
            void Type(string text)
            {
                field.Text = text;
                field.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!,
                    Environment.TickCount, Key.Enter) { RoutedEvent = Keyboard.PreviewKeyDownEvent });
            }
            Type("file:///W:/example.html");
            Check(web.Source == start && tab.Url == start, "The panel address field refuses local files.");
            Type(next);
            await WaitPanel(next);
            Check(tab.Url == start && Tool("Side panel back").IsEnabled, "The panel address has its own navigation history.");
            Tool("Side panel back").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await WaitPanel(start);
            Tool("Side panel forward").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await WaitPanel(next);

            await Evaluate(web, "window.open('/side-panel-unprompted', '_blank') === null");
            await Idle(window, token);
            Check(window.CurrentTabs.Count() == count, "A script cannot open an unsolicited tab from the panel.");
            await Evaluate(web, """
                const link = document.createElement('a');
                link.href = '/side-panel-click';
                link.target = '_blank';
                link.textContent = 'Open a tab';
                link.style.cssText = 'position:fixed;inset:0;z-index:9999;background:white';
                document.body.replaceChildren(link);
                """);
            foreach (var action in new[] { "mousePressed", "mouseReleased" })
                await web.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":22,"y":22,"button":"left","clickCount":1}""").WaitAsync(token);
            for (var n = 0; n < 100 && window.Active?.Url != popup; n++) await Task.Delay(25, token);
            Check(window.Active?.Url == popup && Panel() == panel && web.Source == next,
                "A new-window link clicked in the panel opens a regular tab and preserves the panel.");

            var shy = window.OpenTab(origin + "/side-panel-private", isPrivate: true);
            await Idle(window, token);
            Check(Panel() == null && !window.CanShowWebPanel(shy), "The website panel is unavailable from a private tab.");
            window.ShowWebPanel(shy);
            window.Select(tab);
            await Idle(window, token);
            Check(Panel() == panel && web.Source == next && library.LastPanelSite == start,
                "The panel returns with its existing address and no private URL was saved.");

            window.ChangeSpace(sameProfile);
            await Idle(window, token);
            Check(Panel() == panel && web.Source == next, "The panel stays in the same profile when switching spaces.");
            window.ChangeSpace(otherProfile);
            await Idle(window, token);
            Check(Panel() == null && window.Library.OwnPanelSites.Count == 0 && window.Library.LastPanelSite == null,
                "Switching profiles closes the panel and keeps its websites in the original profile.");

            window.ChangeSpace(firstSpace);
            window.Select(tab);
            window.ShowWebPanel(tab);
            await WaitPanel(start);
            window.WebPanelCommands().Single(item => item.Item1 == "Remove This Site from Side Panel").Item2!();
            Check(library.OwnPanelSites.Count == 0, "Remove This Site takes the saved website out of the menu.");
            Check(window.CloseWebPanel() && !window.CloseWebPanel() && Panel() == null,
                "Closing the panel removes its WebView and is safe to repeat.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.Narrowed, prefs.HideSidebarUntilHover,
                prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.PaneToolbars, prefs.PanelBeside,
                prefs.PanelToolbar, prefs.PrivateTabsInSeparateWindow, prefs.GlobalPrivacyControl) = saved;
        }
    }
}
