using System.Windows.Automation;
using System.Windows.Shell;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFullScreenHelm(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.SidebarOnRight, prefs.NarrowsToIcons,
            prefs.Narrowed, prefs.StripNavigation, prefs.HideSidebarUntilHover, prefs.ShowSidebarButton, prefs.ShowBack,
            prefs.ShowForward, prefs.ShowReload, prefs.EvenNavigation, prefs.LightsInFullScreen, prefs.ButtonsAtTop,
            prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.HideBookmarksButton, prefs.HideExtensionsButton,
            prefs.ExtensionsAtTop, prefs.InstantMotion);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 150;
        prefs.ShowBack = prefs.ShowForward = prefs.ShowReload = prefs.EvenNavigation =
            prefs.NarrowsToIcons = prefs.InstantMotion = true;
        prefs.SidebarOnRight = prefs.Narrowed = prefs.StripNavigation = prefs.HideSidebarUntilHover =
            prefs.ShowSidebarButton = prefs.LightsInFullScreen = prefs.ButtonsAtTop = prefs.AlwaysShowAddress =
            prefs.AddressAbovePage = prefs.HideBookmarksButton = prefs.HideExtensionsButton = prefs.ExtensionsAtTop = false;

        var home = new Tab();
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [home], ActiveId = home.Id };
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730, Spaces = [space], SpaceId = space.Id }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            await Layout();
            var bounds = window.RestoreBounds;
            var chrome = WindowChrome.GetWindowChrome(window);
            CheckRow(65, [30.33, 75, 119.67], "Windowed navigation takes its own evenly spaced row.");

            Check(window.RunShortcut(Key.F11, ModifierKeys.None), "F11 enters browser full screen.");
            await Layout();
            Check(window.WindowFillsScreen && Named("Close") == null, "Full screen hides the caption buttons by default.");
            CheckRow(26, [30.33, 75, 119.67], "Even navigation takes the vacated first row at a narrow titled width.");

            prefs.SidebarOnRight = true;
            await Refresh();
            CheckRow(26, [30.33, 75, 119.67], "The right sidebar spreads navigation within its own column.");
            prefs.SidebarOnRight = false;
            prefs.EvenNavigation = false;
            await Refresh();
            CheckRow(26, [23, 53, 83], "Turning even spacing off packs the buttons at the start.");

            prefs.EvenNavigation = prefs.ShowSidebarButton = true;
            await Refresh();
            Check(Named("Fold or show tabs (Ctrl+S)") is { } fold && Near(Center(fold).X, 23), "The fold control fits at 150 points.");
            CheckRow(26, [53, 83, 113], "Navigation stays packed when the fold control shares the row.");
            prefs.SidebarWidth = 120;
            await Refresh();
            Check(Named("Fold or show tabs (Ctrl+S)") == null, "The fold control gives way at the minimum titled width.");
            CheckRow(26, [25.33, 60, 94.67], "Navigation spreads when the fold control no longer fits.");

            prefs.ShowSidebarButton = false;
            prefs.SidebarWidth = 202;
            prefs.ButtonsAtTop = true;
            await Refresh();
            Check(Named("Extensions (Ctrl+Alt+E)") is { } door && Near(Center(door).Y, 26) &&
                Named("Bookmarks") is { } adjacent && Near(Center(adjacent).Y, 26),
                "Both footer controls fit in the title band with space reserved for a download.");
            prefs.SidebarWidth = 172;
            await Refresh();
            Check(Named("Bookmarks") is { } below && Center(below).Y > 26,
                "The additional Extensions button keeps the group together in the footer when space runs out.");
            prefs.HideExtensionsButton = true;
            await Refresh();
            Check(Named("Bookmarks") is { } bookmarks && Near(Center(bookmarks).Y, 26), "The bookmarks button fits in the title band.");
            CheckRow(26, [23, 53, 83], "Navigation stays packed when footer buttons come up to the title band.");
            prefs.SidebarWidth = 150;
            await Refresh();
            Check(Named("Bookmarks") is { } footer && Center(footer).Y > 26, "Bookmarks returns to the footer at the narrower width.");
            CheckRow(26, [30.33, 75, 119.67], "Navigation spreads when the footer buttons cannot fit in the title band.");

            prefs.ButtonsAtTop = false;
            prefs.HideExtensionsButton = false;
            prefs.SidebarWidth = 176;
            await Refresh();
            CheckRow(26, [23, 53, 83], "At the width that fits the lights, full screen keeps navigation packed.");
            prefs.SidebarWidth = 150;
            prefs.ShowForward = false;
            await Refresh();
            Check(Named("Forward (Ctrl+])") == null && Near(Center(Navigation()[0]).X, 23) &&
                Near(Center(Navigation()[1]).X, 53), "Two visible controls fit beside the lights at 150 points.");
            prefs.SidebarWidth = 140;
            await Refresh();
            CheckRow(26, [39, 101], "A narrower column spreads its two visible navigation controls.");
            prefs.ShowBack = false;
            await Refresh();
            CheckRow(26, [23], "One visible navigation control stays at the start.");
            prefs.ShowBack = prefs.ShowForward = true;

            const string extension = "abcdefghijklmnopabcdefghijklmnop";
            window.Library.ExtensionPages.Add(extension, new ExtensionEntry("Toolbar fixture", null, null, null));
            prefs.SidebarWidth = 120;
            prefs.AlwaysShowAddress = prefs.ExtensionsAtTop = true;
            const string puzzle = "Extensions (Ctrl+Alt+E)";
            await Refresh();
            Check(Named(puzzle) is { } wrappedPuzzle && Near(Center(wrappedPuzzle).Y, 26),
                "The extensions button stays in the title band when navigation has to wrap.");
            CheckRow(65, [25.33, 60, 94.67], "The extensions button pushes navigation onto its own row at the minimum width.");
            prefs.SidebarWidth = 150;
            await Refresh();
            CheckRow(26, [26, 62, 98], "Navigation spreads into the space beside the extensions button when both fit.");
            window.Library.ExtensionPages.Remove(extension);

            prefs.AddressAbovePage = true;
            await Refresh();
            var toolbar = VisualChildren(window).OfType<Border>().Single(item => AutomationProperties.GetAutomationId(item) == "PageToolbar");
            Check(Navigation().All(button => toolbar.IsAncestorOf(button)), "Above-page address moves navigation to the Windows page toolbar.");
            prefs.AddressAbovePage = prefs.AlwaysShowAddress = false;
            prefs.Sidebar = SidebarState.Icons;
            await Refresh();
            var icons = Navigation();
            Check(icons.All(button => Near(Center(button).X, Center(icons[0]).X)) &&
                Near(icons[0].TranslatePoint(new Point(), window).Y, 8) &&
                Center(icons[0]).Y < Center(icons[1]).Y && Center(icons[1]).Y < Center(icons[2]).Y,
                "The icons-only sidebar starts its vertical navigation under the short full-screen band.");

            prefs.Sidebar = SidebarState.Full;
            prefs.Narrowed = true;
            await Refresh();
            Check(Navigation().Length == 0, "The narrowed strip hides navigation unless enabled for the strip.");
            prefs.StripNavigation = true;
            await Refresh();
            Check(Near(Navigation()[0].TranslatePoint(new Point(), window).Y, 8), "Enabling strip navigation uses the same short band.");
            prefs.LightsInFullScreen = true;
            await Refresh();
            Check(Named("Exit full screen")?.Parent is StackPanel { Orientation: Orientation.Vertical } &&
                Near(Navigation()[0].TranslatePoint(new Point(), window).Y, Metrics.iconLights) &&
                Near(Navigation()[0].ActualHeight, 26) && Near(Center(Navigation()[1]).Y - Center(Navigation()[0]).Y, 30),
                "Optional full-screen lights share the 80-point drag band above the stacked navigation controls.");
            prefs.Narrowed = false;
            await Refresh();
            Check(Named("Exit full screen")?.Parent is StackPanel { Orientation: Orientation.Horizontal }, "The titled column restores the horizontal lights.");
            CheckRow(65, [30.33, 75, 119.67], "Visible full-screen lights use the usual second row at the narrow width.");

            prefs.LightsInFullScreen = false;
            await Refresh();
            Check(window.RunShortcut(Key.F11, ModifierKeys.None), "F11 leaves browser full screen.");
            await Layout();
            var restored = window.RestoreBounds;
            Check(!window.WindowFillsScreen && Named("Close") != null && WindowChrome.GetWindowChrome(window) == chrome &&
                Near(restored.X, bounds.X) && Near(restored.Y, bounds.Y) &&
                Near(restored.Width, bounds.Width) && Near(restored.Height, bounds.Height),
                "F11 restores the native frame, caption buttons and normal window bounds.");
            CheckRow(65, [30.33, 75, 119.67], "Leaving full screen returns navigation to its original second row.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.SidebarOnRight, prefs.NarrowsToIcons,
                prefs.Narrowed, prefs.StripNavigation, prefs.HideSidebarUntilHover, prefs.ShowSidebarButton, prefs.ShowBack,
                prefs.ShowForward, prefs.ShowReload, prefs.EvenNavigation, prefs.LightsInFullScreen, prefs.ButtonsAtTop,
                prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.HideBookmarksButton, prefs.HideExtensionsButton,
                prefs.ExtensionsAtTop, prefs.InstantMotion) = before;
        }

        Button? Named(string name) => VisualChildren(window).OfType<Button>().SingleOrDefault(button =>
            button.IsVisible && AutomationProperties.GetName(button) == name);
        Button[] Navigation() => new[] { "Back (Ctrl+[)", "Forward (Ctrl+])", "Reload (Ctrl+R)" }.Select(Named).OfType<Button>().ToArray();
        Point Center(FrameworkElement element) => element.TranslatePoint(new Point(element.ActualWidth / 2, element.ActualHeight / 2), window);
        static bool Near(double a, double b) => Math.Abs(a - b) < 1;
        async Task Layout()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }
        Task Refresh()
        {
            window.RefreshPreferences();
            return Layout();
        }
        void CheckRow(double y, double[] positions, string message)
        {
            var buttons = Navigation();
            var left = prefs.SidebarOnRight ? window.ActualWidth - prefs.SidebarWidth : 0;
            Check(buttons.Length == positions.Length && buttons.Select((button, index) =>
                Near(Center(button).X, left + positions[index]) && Near(Center(button).Y, y) &&
                Near(button.ActualWidth, 26) && Near(button.ActualHeight, 26)).All(fits => fits), message);
        }
    }
}
