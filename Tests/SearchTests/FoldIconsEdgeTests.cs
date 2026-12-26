using System.Windows.Automation;
using System.Windows.Shell;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFoldedColumn(App app, string origin, CancellationToken token)
    {
        var p = app.Prefs;
        var before = (p.Sidebar, p.Layout, p.PageCard, p.FloatingColumn, p.SquareFolded, p.SlidesColumn,
            p.FoldStaysPut, p.HideSidebarUntilHover, p.InstantMotion, p.SidebarOnRight, p.FoldToIcons, p.Narrowed);
        p.Layout = TabLayout.Sidebar;
        p.Sidebar = SidebarState.Hidden;
        p.SquareFolded = true;
        p.SlidesColumn = p.HideSidebarUntilHover = p.FoldStaysPut = p.Narrowed = false;
        var tab = new Tab { Url = origin + "/fold" };
        var space = new Workspace { Tabs = [tab], ActiveId = tab.Id, Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        // This fixture drives reveal and dismissal explicitly. A real mouse
        // leaving the animated column would legitimately dismiss it as well.
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowInTaskbar = window.ShowActivated = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            var view = window.GetPage(tab);
            await WaitFor(view, "/fold", token);
            await Idle(window, token);
            await view.Execute("""
                document.body.innerHTML = '<button style="position:fixed;left:0;top:0;width:45px;height:60px">Site</button>';
                """);
            Check(await window.PageHasEdgeTarget(view.View.TranslatePoint(new Point(10, 25), window)) == true &&
                await window.PageHasEdgeTarget(view.View.TranslatePoint(new Point(10, 175), window)) == false,
                "The wider edge leaves an interactive button to the website and detects blank space.");

            async Task<Rect> Bounds()
            {
                await Idle(window, token);
                return new Rect(view.View.TranslatePoint(new Point(), window), view.View.RenderSize);
            }
            Border Card() => VisualChildren(window).OfType<Border>().Single(item =>
                AutomationProperties.GetAutomationId(item) == "FoldedColumn");

            foreach (var right in new[] { false, true })
            foreach (var cards in new[] { false, true })
            {
                p.PageCard = cards;
                p.SidebarOnRight = right;
                p.FloatingColumn = !cards;
                window.RefreshPreferences();
                var bounds = await Bounds();
                Check(window.HasSquareCorners && WindowChrome.GetWindowChrome(window)!.CornerRadius.TopLeft == 0,
                    "The folded window has square corners by request.");
                window.ShowEdgeColumn(true);
                Check(bounds == await Bounds() && window.IsFloatingColumn && Card().CornerRadius.TopLeft > 0,
                    "A card revealed over the page does not move or resize it.");
                Check((Card().TranslatePoint(new Point(), window).X > window.ActualWidth * .4) == right,
                    "The card opens at the chosen side.");
                window.ShowEdgeColumn(false);
                Check(!window.IsFloatingColumn && bounds == await Bounds(), "Leaving the card restores the edge.");
            }
            p.PageCard = p.FloatingColumn = false;
            p.SidebarOnRight = false;
            window.RefreshPreferences();
            window.ShowEdgeColumn(true);
            Check(Card().CornerRadius.TopLeft == 0 && Card().Margin.Left == 0, "Edge to edge can stay flush.");
            window.ShowEdgeColumn(false);
            window.ExecuteCommand("sidebar");
            Check(!window.HasSquareCorners && p.Sidebar == SidebarState.Full, "Ctrl+S restores normal corners.");
            var docked = await Bounds();
            p.HideSidebarUntilHover = p.FoldStaysPut = true;
            window.RefreshPreferences();
            var hidden = await Bounds();
            Check(hidden.Width > docked.Width && !window.IsFloatingColumn && p.Sidebar == SidebarState.Full,
                "Automatic hiding gives the full width to the page without changing tab placement.");
            window.ShowEdgeColumn(true);
            Check(hidden == await Bounds() && window.IsFloatingColumn,
                "A saved manual-fold restriction does not prevent automatic edge reveal.");
            window.ShowEdgeColumn(false);
            Check(window.RunShortcut(Key.S, ModifierKeys.Control), "Ctrl+S handles a column hidden until hover.");
            await Idle(window, token);
            Check(docked == await Bounds() && !window.IsFloatingColumn && p.HideSidebarUntilHover,
                "Ctrl+S keeps the column out without changing the saved preference.");
            Check(window.RunShortcut(Key.S, ModifierKeys.Control), "A second Ctrl+S returns to automatic hiding.");
            await Idle(window, token);
            Check(hidden == await Bounds(), "The whole page width returns after undocking.");
            p.HideSidebarUntilHover = p.FoldStaysPut = false;
            p.FoldToIcons = true;
            window.ExecuteCommand("sidebar");
            var strip = await Bounds();
            Check(p.Sidebar == SidebarState.Icons && strip.Left > 0, "Icon mode leaves the page beside the tiles.");
            window.ShowEdgeColumn(true);
            Check(strip == await Bounds() && Card().ActualWidth > strip.Left, "Titles open over the page beside icons.");
            window.ShowEdgeColumn(false);
            p.FoldStaysPut = true;
            window.RefreshPreferences();
            window.ShowEdgeColumn(true);
            Check(!window.IsFloatingColumn && strip == await Bounds(), "Manual-only icons ignore edge hover.");

            p.FoldStaysPut = p.FoldToIcons = false;
            p.Layout = TabLayout.AcrossTop;
            p.Sidebar = SidebarState.Hidden;
            window.RefreshPreferences();
            var top = await Bounds();
            window.ShowEdgeColumn(true);
            Check(top == await Bounds() && Card().ActualWidth > window.ActualWidth * .9, "The hidden strip overlays the page.");
            window.ShowEdgeColumn(false);
            p.Layout = TabLayout.Sidebar;
            p.SlidesColumn = true;
            p.InstantMotion = false;
            window.RefreshPreferences();
            window.ShowEdgeColumn(true);
            window.ShowEdgeColumn(false);
            window.ShowEdgeColumn(true);
            // Let the old slide-out finish, then check the new slide has
            // settled even if the compositor was slow to deliver its last frame.
            await Task.Delay(320, token);
            for (var frame = 0; frame < 25 && window.IsFloatingColumn &&
                (Card().RenderTransform != Transform.Identity || Card().Opacity < 1); frame++)
                await Task.Delay(20, token);
            Check(window.IsFloatingColumn && Card().IsHitTestVisible && Card().Opacity == 1 &&
                Card().RenderTransform == Transform.Identity, "Reopening cancels a previous slide-out.");
            p.InstantMotion = true;
            window.ShowEdgeColumn(false);
            Check(!window.IsFloatingColumn && !VisualChildren(window).OfType<Border>().Any(item =>
                AutomationProperties.GetAutomationId(item) == "FoldedColumn"), "Reduce animations is immediate.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(space.Profile);
            (p.Sidebar, p.Layout, p.PageCard, p.FloatingColumn, p.SquareFolded, p.SlidesColumn,
                p.FoldStaysPut, p.HideSidebarUntilHover, p.InstantMotion, p.SidebarOnRight, p.FoldToIcons, p.Narrowed) = before;
            app.PreferencesChanged();
        }
    }
}
