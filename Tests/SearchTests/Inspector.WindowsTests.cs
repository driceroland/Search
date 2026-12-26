using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private delegate bool WindowVisitor(nint hwnd, nint state);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(WindowVisitor visitor, nint state);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(nint hwnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool PostMessage(nint hwnd, uint message, nint wParam, nint lParam);

    // WebView2 owns multiple top-level windows. Identify only the one inspecting
    // this run's unique loopback document, independent of title localization.
    private static nint ExternalInspector(uint browserProcess, string marker)
    {
        nint found = 0;
        var title = new StringBuilder(512);
        EnumWindows((hwnd, state) =>
        {
            GetWindowThreadProcessId(hwnd, out var owner);
            if (owner != browserProcess || GetWindowText(hwnd, title, title.Capacity) == 0 ||
                !title.ToString().Contains(marker, StringComparison.Ordinal)) return true;
            found = hwnd;
            return false;
        }, 0);
        return found;
    }

    private static async Task ExerciseWebInspector(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("Web Inspector tests require local pages.");
        var fixtureOrigin = JsonSerializer.Serialize(new Uri(origin).GetLeftPart(UriPartial.Authority));

        var prefs = app.Prefs;
        var saved = (prefs.EnableDeveloperTools, prefs.InspectorChrome, prefs.InspectorDark, prefs.Look);
        prefs.EnableDeveloperTools = true;
        prefs.InspectorChrome = prefs.InspectorDark = false;
        prefs.Look = Look.Light;
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Width = 1080, Height = 720, SpaceId = space.Id, Spaces = [space] });

        T? Element<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>().FirstOrDefault(
            item => item.IsVisible && AutomationProperties.GetAutomationId(item) == id);
        async Task Until(Func<bool> done, string reason)
        {
            for (var attempt = 0; attempt < 120; attempt++)
            {
                if (done()) return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException(reason);
        }
        bool ConsoleHas(string text) => Element<ListBox>("WebInspectorConsole")?.Items.Cast<string>().Any(
            line => line.Contains(text, StringComparison.Ordinal)) == true;
        void Submit(string expression)
        {
            var prompt = Element<TextBox>("WebInspectorPrompt")!;
            prompt.Text = expression;
            prompt.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!,
                Environment.TickCount, Key.Enter) { RoutedEvent = Keyboard.KeyDownEvent });
        }

        try
        {
            window.ToggleWebInspector();
            Check(Element<InspectorView>("WebInspector") is null, "A new empty tab has no inspector.");
            var first = window.OpenTab(origin + "/inspector-first");
            var firstPage = window.GetPage(first);
            await WaitFor(firstPage, "/inspector-first", token);
            Check(await firstPage.Execute($"location.origin === {fixtureOrigin}") == "true",
                "The first fixture loaded a real loopback document.");
            await firstPage.Execute("document.body.innerHTML='<main id=\"inspector-target\" style=\"position:fixed;inset:0\">Inspector marker</main>'");

            Check(window.RunShortcut(Key.I, ModifierKeys.Control | ModifierKeys.Shift), "The Web Inspector shortcut is registered.");
            await Until(() => Element<TreeView>("WebInspectorElements")?.Items.Count > 0, "The Elements tree did not load.");
            var inspector = Element<InspectorView>("WebInspector")!;
            Check(inspector.Target == firstPage && inspector.Placement == InspectorDock.Right && inspector.ActualHeight > 260,
                "The inspector is docked alongside the selected page.");
            window.InspectWebElement(firstPage, firstPage.InspectorDocument, 25, 25);
            await Until(() => Element<TextBox>("WebInspectorNode")?.Text.Contains("inspector-target") == true,
                "Inspect Element did not reveal the DOM node at the page location.");

            var dock = VisualChildren(inspector).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Dock Web Inspector");
            dock.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(dock.ContextMenu.IsOpen && dock.ContextMenu.FontFamily == Design.SmallText &&
                (SystemParameters.HighContrast ||
                    dock.ContextMenu.Template.FindName("MenuSurface", dock.ContextMenu) is Border { CornerRadius.TopLeft: 9 }),
                "The docking picker shares Search’s popup surface and font.");
            var menu = dock.ContextMenu.Items.OfType<MenuItem>().Single(entry => Equals(entry.Header, "Dock bottom"));
            dock.ContextMenu.IsOpen = false;
            menu.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Idle(window, token);
            Check(inspector.Placement == InspectorDock.Bottom && inspector.ActualWidth > inspector.ActualHeight,
                "The bottom dock spans the page and keeps its vertical extent.");

            Check(window.RunShortcut(Key.J, ModifierKeys.Control | ModifierKeys.Alt), "The Web Console shortcut is registered.");
            await Until(() => Element<TextBox>("WebInspectorPrompt") is not null, "The console did not open.");
            await Until(() => window.InspectorOwnsKeyboard, "The console did not receive keyboard focus.");
            Check(window.RunShortcut(Key.F, ModifierKeys.Control) &&
                Element<TextBox>("WebInspectorFilter")?.IsKeyboardFocusWithin == true,
                "Find stays inside the focused inspector.");
            Submit("document.querySelector('main').textContent.toUpperCase()");
            await Until(() => ConsoleHas("INSPECTOR MARKER"), "The console did not evaluate in the selected page.");
            await firstPage.Execute("console.warn('inspector-console-warning')");
            await Until(() => ConsoleHas("[warning] inspector-console-warning"), "The console did not show a warning from the page.");

            prefs.InspectorChrome = prefs.InspectorDark = true;
            app.RefreshWebInspectors();
            if (!SystemParameters.HighContrast)
                Check(((SolidColorBrush)inspector.Background).Color == Color.FromRgb(0x1f, 0x1f, 0x1f),
                    "The open inspector adopts Chrome colors and can stay dark on a light window.");
            prefs.InspectorChrome = prefs.InspectorDark = false;
            app.RefreshWebInspectors();
            if (!SystemParameters.HighContrast)
                Check(((SolidColorBrush)inspector.Background).Color == Colors.White,
                    "Turning the settings off restores the window appearance.");

            Check(window.RunShortcut(Key.C, ModifierKeys.Control | ModifierKeys.Alt), "The element picker shortcut is registered.");
            await Until(() => inspector.PickingElement, "Inspect Element did not start the WebView2 element picker.");
            Check(window.CancelWebInspectorPick(), "Escape cancels an active picker.");
            await Until(() => !inspector.PickingElement, "The WebView2 element picker did not stop.");

            await firstPage.Execute("document.querySelector('main').id='picker-target'");
            window.ExecuteCommand("view.inspectElement");
            await Until(() => inspector.PickingElement, "Inspect Element did not restart the element picker.");
            var core = firstPage.Core!;
            await InspectorProtocol.Call(core, "Input.dispatchMouseEvent", new { type = "mouseMoved", x = 25, y = 25 });
            await InspectorProtocol.Call(core, "Input.dispatchMouseEvent",
                new { type = "mousePressed", x = 25, y = 25, button = "left", clickCount = 1 });
            await InspectorProtocol.Call(core, "Input.dispatchMouseEvent",
                new { type = "mouseReleased", x = 25, y = 25, button = "left", clickCount = 1 });
            await Until(() => !inspector.PickingElement && Element<TextBox>("WebInspectorNode")?.Text.Contains("picker-target") == true,
                "Clicking the page did not reveal the picked element and end picking.");

            var second = window.OpenTab(origin + "/inspector-second");
            var secondPage = window.GetPage(second);
            await WaitFor(secondPage, "/inspector-second", token);
            Check(await secondPage.Execute($"location.origin === {fixtureOrigin}") == "true",
                "The second fixture loaded a real loopback document.");
            await secondPage.Execute("document.body.innerHTML='<main>Second inspector marker</main>'");
            Check(Element<InspectorView>("WebInspector") is null, "The first page's dock disappears while another page is selected.");
            window.ShowWebConsole();
            Submit("document.querySelector('main').textContent.toUpperCase()");
            await Until(() => ConsoleHas("SECOND INSPECTOR MARKER"), "The second page did not get its own console.");
            Check(!Element<ListBox>("WebInspectorConsole")!.Items.Contains("INSPECTOR MARKER"),
                "The second page does not evaluate in the first page's document.");
            Check(!ConsoleHas("inspector-console-warning"), "The inspector keeps logs with the page that produced them.");
            window.Select(first);
            await Until(() => Element<InspectorView>("WebInspector") == inspector, "The first page did not get its dock back.");
            Check(inspector.Placement == InspectorDock.Bottom, "Changing tabs preserves the first page's dock position.");
            window.ToggleWebInspector();
            Check(!firstPage.WebInspectorOpen && secondPage.WebInspectorOpen && Element<InspectorView>("WebInspector") is null,
                "Toggling the inspector closes the selected page's dock.");
            prefs.EnableDeveloperTools = false;
            app.RefreshWebInspectors();
            Check(!secondPage.WebInspectorOpen, "Disabling developer tools also closes background docks.");

            var path = "/inspector-standalone-" + Guid.NewGuid().ToString("N");
            var tab = window.OpenTab(origin + path);
            var target = window.GetPage(tab);
            await WaitFor(target, path, token);
            var pid = target.Core!.BrowserProcessId;
            var marker = new Uri(origin).Authority + path;
            Check(ExternalInspector(pid, marker) == 0, "The new page starts without an external inspector.");
            prefs.EnableDeveloperTools = true;
            Check(window.RunShortcut(Key.F12, ModifierKeys.None), "F12 is routed to WebView2.");
            await Until(() => ExternalInspector(pid, marker) != 0, "F12 did not open DevTools for the active page.");
            var tools = ExternalInspector(pid, marker);
            Check(tools != 0 && PostMessage(tools, 0x0010 /* WM_CLOSE */, 0, 0), "Close the fixture's DevTools window.");
            await Until(() => ExternalInspector(pid, marker) == 0, "The external inspector did not close.");
            Check(!target.WebInspectorOpen && await target.Execute("location.pathname") == JsonSerializer.Serialize(path),
                "Closing external DevTools leaves the inspected page intact and the Search dock closed.");
        }
        finally
        {
            window.Close();
            (prefs.EnableDeveloperTools, prefs.InspectorChrome, prefs.InspectorDark, prefs.Look) = saved;
        }
    }
}
