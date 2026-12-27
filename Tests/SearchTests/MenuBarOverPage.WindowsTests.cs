using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseMenuBarOverPage(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest, "The command strip test uses an isolated offscreen window.");
        var prefs = app.Prefs;
        var before = (prefs.MenuBarOverPage, prefs.LightsInFullScreen, prefs.FloatingNewTab, prefs.NewTabsPrivate, prefs.HomePage);
        prefs.MenuBarOverPage = prefs.LightsInFullScreen = prefs.FloatingNewTab = prefs.NewTabsPrivate = false;
        prefs.HomePage = "";
        var window = app.OpenWindow(new WindowSession(), show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            var tab = window.OpenTab(origin + "/fullscreen-menu-bar", focus: false);
            var page = window.GetPage(tab);
            await WaitFor(page, "/fullscreen-menu-bar", token);
            Check(window.MenuBarPointerForSmoke(0) == null, "The edge has no strip outside browser full screen.");
            var core = page.Core!;
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            var scale = VisualTreeHelper.GetDpi(window).DpiScaleY;
            var insideStrip = (int)Math.Ceiling(14 * scale);
            Check(window.MenuBarPointerForSmoke(insideStrip) == null && window.MenuBarPointerForSmoke(0, onBrowser: false) == null,
                "The strip starts hidden and only the active browser's top edge can show it.");
            var stageTop = window.MenuBarStageTopForSmoke();
            var dimensions = await page.Execute("[innerWidth, innerHeight]")
                ?? throw new InvalidOperationException("The fullscreen page did not return its viewport dimensions.");
            await page.Execute("window.menuBarDraft = 17");

            var surface = window.MenuBarPointerForSmoke(0)!;
            await Idle(window, token);
            var source = (HwndSource)PresentationSource.FromVisual(surface);
            var owner = new WindowInteropHelper(window).Handle;
            Check(source.Handle != 0 && GetMenuBarOwnerForSmoke(source.Handle, 4) == owner,
                "The live strip has a native surface owned by this browser above the WebView2 content.");
            Check(SendMessage(source.Handle, 0x0021, source.Handle, 0x02010001) == 3,
                "A client-area click on the strip keeps the browser active and is delivered to the strip.");
            var commands = VisualChildren(surface).OfType<Button>().ToDictionary(AutomationProperties.GetName);
            Check(commands.Keys.ToHashSet().SetEquals(["New tab", "Find on page", "Settings", "Exit full screen"]),
                "The strip contains live Search commands.");
            Check(Math.Abs(window.MenuBarStageTopForSmoke() - stageTop - surface.ActualHeight * scale) <= 1,
                "With the setting off, the page moves by the revealed strip height.");
            Check(ReferenceEquals(surface, window.MenuBarPointerForSmoke(insideStrip)), "The strip stays visible while crossing its controls.");

            prefs.MenuBarOverPage = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(ReferenceEquals(surface, window.MenuBarPointerForSmoke(insideStrip)) &&
                Math.Abs(window.MenuBarStageTopForSmoke() - stageTop) <= 1 &&
                await page.Execute("[innerWidth, innerHeight]") == dimensions,
                "Changing the setting with the strip open restores the exact page position and viewport.");
            Check(window.MenuBarPointerForSmoke((int)Math.Ceiling(40 * scale)) == null &&
                Math.Abs(window.MenuBarStageTopForSmoke() - stageTop) <= 1,
                "Leaving the strip hides it without shifting overlay pages.");
            surface = window.MenuBarPointerForSmoke(0)!;
            await Idle(window, token);
            Check(Math.Abs(window.MenuBarStageTopForSmoke() - stageTop) <= 1 && page.Core == core &&
                await page.Execute("[innerWidth, innerHeight, window.menuBarDraft]") == dimensions[..^1] + ",17]",
                "Overlay reveal preserves the same WebView2 controller, viewport and document state.");

            prefs.MenuBarOverPage = false;
            prefs.LightsInFullScreen = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(ReferenceEquals(surface, window.MenuBarPointerForSmoke(insideStrip)) &&
                Math.Abs(window.MenuBarStageTopForSmoke() - stageTop) <= 1,
                "The window buttons beside the tabs keep the page in place while the strip reveals.");
            prefs.LightsInFullScreen = false;
            window.RefreshPreferences();

            Check(window.MenuBarSuppressedForVideoForSmoke(page) && PresentationSource.FromVisual(surface) == null,
                "A fullscreen page clears the open strip and blocks later reveals.");

            surface = window.MenuBarPointerForSmoke(0)!;
            void Press(string title)
            {
                var button = VisualChildren(surface).OfType<Button>().Single(item => AutomationProperties.GetName(item) == title);
                button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));
            }
            Press("Find on page");
            Check(window.MenuBarFindShownForSmoke, "Find opens from the strip over the live page.");
            Press("Settings");
            Check(window.Active?.Url == Address.Settings, "Settings opens from the strip while the browser remains fullscreen.");
            Press("New tab");
            Check(window.Active?.Url == Address.Blank, "New tab opens a page from the strip.");
            Press("Exit full screen");
            Check(!window.WindowFillsScreen && window.MenuBarPointerForSmoke(0) == null &&
                PresentationSource.FromVisual(surface) == null, "Exit is actionable and destroys the strip's native surface.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.MenuBarOverPage, prefs.LightsInFullScreen, prefs.FloatingNewTab, prefs.NewTabsPrivate, prefs.HomePage) = before;
        }
    }

    [DllImport("user32.dll", EntryPoint = "GetWindow")]
    private static extern nint GetMenuBarOwnerForSmoke(nint window, uint command);
}

internal sealed partial class BrowserWindow
{
    internal FrameworkElement? MenuBarPointerForSmoke(int physicalY, bool onBrowser = true)
    {
        UpdateFullScreenMenuBarPointer(onBrowser, physicalY);
        return fullScreenMenuBar?.RootVisual as FrameworkElement;
    }

    internal bool MenuBarSuppressedForVideoForSmoke(TabPage page)
    {
        fullScreenPage = page;
        try
        {
            RefreshFullScreenMenuBar();
            return MenuBarPointerForSmoke(0) == null;
        }
        finally
        {
            fullScreenPage = null;
            RefreshFullScreenMenuBar();
        }
    }

    internal bool MenuBarFindShownForSmoke => findPill != null;
    internal double MenuBarStageTopForSmoke() => stage.PointToScreen(default).Y;
}
