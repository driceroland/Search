using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseNarrowStrip(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.NarrowsToIcons, prefs.Narrowed,
            prefs.StripNavigation, prefs.IconCloseOnEveryTab, prefs.IconCloseInMiddle, prefs.EvenNavigation);
        var current = new Tab { Name = "Current strip page" };
        var other = new Tab { Name = "Background strip page" };
        var space = new Workspace { Tabs = [current, other], ActiveId = current.Id };
        prefs.Layout = TabLayout.Sidebar;
        prefs.NarrowsToIcons = true;
        prefs.SidebarWidth = 260;
        prefs.HoldSidebar(82);
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        Button? Find(string title) => VisualChildren(window).OfType<Button>()
            .FirstOrDefault(button => AutomationProperties.GetName(button) == title);
        void Enter(Tab tab) => Find(tab.Label)!.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, Environment.TickCount)
            { RoutedEvent = Mouse.MouseEnterEvent });
        try
        {
            await Idle(window, token);
            Check(CaptionOrientation(window) == Orientation.Vertical && Find("Back (Ctrl+[)") == null,
                "The strip stacks native controls and leaves navigation on the keyboard by default.");
            prefs.StripNavigation = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(Find("Back (Ctrl+[)") is { IsVisible: true }, "Back, forward and reload can appear in the strip.");
            window.RunShortcut(Key.S, ModifierKeys.Control);
            await Idle(window, token);
            Check(prefs.ColumnWidth == 260 && !prefs.IconColumn && CaptionOrientation(window) == Orientation.Horizontal,
                "Ctrl+S restores titles and the previous column width.");
            prefs.HoldSidebar(130);
            prefs.EvenNavigation = true;
            window.RefreshPreferences();
            await Idle(window, token);
            var back = Find("Back (Ctrl+[)")!;
            var forward = Find("Forward (Ctrl+])")!;
            var reload = Find("Reload (Ctrl+R)")!;
            Check(back.ActualWidth > 29 && Math.Abs(back.ActualWidth - forward.ActualWidth) < 1.1 &&
                Math.Abs(forward.ActualWidth - reload.ActualWidth) < 1.1, "The narrow navigation row divides the width evenly.");
            prefs.Sidebar = SidebarState.Icons;
            prefs.StripNavigation = false;
            prefs.IconCloseOnEveryTab = prefs.IconCloseInMiddle = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(Find("Back (Ctrl+[)") is { IsVisible: true }, "Icons only always has navigation when enabled.");
            Enter(current);
            Check(Find("Close " + current.Label) is { IsVisible: true, HorizontalAlignment: HorizontalAlignment.Center },
                "The active tile shows a middle close button immediately.");
            Enter(other);
            Check(Find("Close " + other.Label) is { IsVisible: false }, "The corner close button waits for a dwell.");
            await Task.Delay(580, token);
            Check(Find("Close " + other.Label) is { IsVisible: true, HorizontalAlignment: HorizontalAlignment.Left },
                "A background tab has only a corner cross.");
            Invoke(window, "Close " + other.Label);
            await Idle(window, token);
            Check(window.Active == current && !space.Tabs.Contains(other), "The background tab closes without being picked.");
        }
        finally
        {
            window.Close();
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.NarrowsToIcons, prefs.Narrowed,
                prefs.StripNavigation, prefs.IconCloseOnEveryTab, prefs.IconCloseInMiddle, prefs.EvenNavigation) = before;
            app.PreferencesChanged();
        }
    }
}
