using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSplitControls(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.PaneToolbars, prefs.SplitControls, prefs.SplitsSideBySide, prefs.SplitsOnDrop,
            prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover,
            prefs.Narrowed, prefs.FloatingAddressOnClick, prefs.ShowFullAddress, prefs.ShowBack, prefs.ShowForward,
            prefs.ShowReload, prefs.KeepPeeksOpen);
        prefs.PaneToolbars = prefs.SplitControls = prefs.SplitsSideBySide = false;
        prefs.AlwaysShowAddress = prefs.AddressAbovePage = prefs.SplitsOnDrop = prefs.ShowFullAddress = true;
        prefs.HideSidebarUntilHover = prefs.Narrowed = prefs.FloatingAddressOnClick = false;
        prefs.ShowBack = prefs.ShowForward = prefs.ShowReload = true;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        var a = new Tab { Url = origin + "/panel-a" };
        var b = new Tab { Url = origin + "/panel-b" };
        var c = new Tab { Url = origin + "/panel-c" };
        var space = new Workspace { Tabs = [a, b, c], ActiveId = b.Id, Splits = [[a.Id, b.Id, c.Id]] };
        var window = app.OpenWindow(new WindowSession { Width = 1180, Height = 707, SpaceId = space.Id, Spaces = [space] },
            show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        Border? Part(string name, Tab tab) => VisualChildren(window).OfType<Border>().FirstOrDefault(element =>
            AutomationProperties.GetAutomationId(element) == name + "-" + tab.Id);
        Border Toolbar(Tab tab) => Part("PaneToolbar", tab) ?? throw new InvalidOperationException("Missing pane toolbar.");
        Border Controls(Tab tab) => Part("SplitControls", tab) ?? throw new InvalidOperationException("Missing split controls.");
        UniformGrid Row(Tab tab) => (UniformGrid)(Part("SplitRow", tab)?.Child ??
            throw new InvalidOperationException("Missing split row."));
        static Button Find(DependencyObject root, string name) => VisualChildren(root).OfType<Button>().Single(button =>
            AutomationProperties.GetName(button) == name);
        static void Press(Button button) => button.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
        async Task Refresh()
        {
            window.RefreshPreferences();
            await Idle(window, token);
        }

        try
        {
            var left = window.GetPage(a);
            var middle = window.GetPage(b);
            var right = window.GetPage(c);
            await WaitFor(left, "/panel-a", token);
            await WaitFor(middle, "/panel-b", token);
            await WaitFor(right, "/panel-c", token);
            await Idle(window, token);
            window.HoverSplitPane(a);
            Check(Part("SplitControls", a) == null && Part("PaneToolbar", a) == null && Row(a).Rows == 3,
                "The column starts with stacked split titles and no overlay or per-page toolbars.");

            prefs.SplitControls = prefs.SplitsSideBySide = true;
            space.SetSplitWidths(space.Panes, [.3, .45, .25]);
            await Refresh();
            Check(Row(a) is { Rows: 1, Columns: 3 }, "A split can be one row with three equal tab buttons.");
            var halves = Row(a).Children.OfType<Grid>().Select(part => part.Children.OfType<Button>().Single()).ToArray();
            var crosses = halves.Select(half => ((DockPanel)half.Content).Children.OfType<Button>().Single(button =>
                AutomationProperties.GetName(button).StartsWith("Close ", StringComparison.Ordinal))).ToArray();
            Check(crosses.All(button => !button.IsVisible), "No close button over a split row without a pointer.");
            for (var index = 0; index < halves.Length; index++)
            {
                var half = halves[index];
                half.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0) { RoutedEvent = Mouse.MouseEnterEvent });
                window.UpdateLayout();
                var cross = crosses[index];
                var edge = cross.TranslatePoint(new Point(cross.ActualWidth, 0), half).X;
                Check(cross.IsVisible && crosses.Count(button => button.IsVisible) == 1 &&
                    edge <= half.ActualWidth && edge >= half.ActualWidth - 8,
                    "Only the hovered tab shows its own cross at the end of its share.");
                half.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0) { RoutedEvent = Mouse.MouseLeaveEvent });
            }
            window.HoverSplitPane(a);
            Check(Controls(a).IsVisible && !Controls(b).IsVisible && !Find(Controls(a), "Move Left").IsEnabled &&
                Find(Controls(a), "Move Right").IsEnabled, "Only the page under the pointer shows its available moves.");
            window.HoverSplitPane(c);
            Check(Controls(c).IsVisible && !Controls(a).IsVisible && !Find(Controls(c), "Move Right").IsEnabled,
                "The last pane has no Move Right.");
            window.HoverSplitPane(null);
            Check(!Controls(c).IsVisible, "The capsule disappears when the pointer leaves.");
            var leftWidth = left.View.ActualWidth;
            window.HoverSplitPane(a);
            Press(Find(Controls(a), "Move Right"));
            await Idle(window, token);
            Check(space.Panes.SequenceEqual([b.Id, a.Id, c.Id]) && space.Tabs.SequenceEqual([b, a, c]) &&
                Math.Abs(left.View.ActualWidth - leftWidth) < 2 && window.Active == b,
                "Moving an unfocused page carries its width, tab row and existing WebView2 with it.");
            var divider = VisualChildren(window).OfType<GridSplitter>().First(item =>
                AutomationProperties.GetName(item) == "Resize split pages");
            var even = divider.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Even Out"));
            even.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Idle(window, token);
            Check(Math.Abs(left.View.ActualWidth - middle.View.ActualWidth) < 2 && Math.Abs(space.PaneShare(c.Id) - 1d / 3) < 1e-6,
                "Even Out resets the divider sizes.");

            prefs.PaneToolbars = true;
            await Refresh();
            Check(Part("SplitControls", a) == null && Toolbar(a).ActualHeight == 40 &&
                VisualChildren(window).OfType<Button>().Count(item => AutomationProperties.GetName(item) == "Address (Ctrl+L)") == 3,
                "A 40-point toolbar per page replaces both the common address bar and the hover capsule.");
            Press(Find(Toolbar(c), "Address (Ctrl+L)"));
            await Idle(window, token);
            Check(window.Active == c && !window.FloatingAddressVisible && window.RunShortcut(Key.Escape, ModifierKeys.None),
                "A pane's address opens the shared anchored suggestions on that tab.");
            await left.Execute("history.pushState(null,'','/pane-a-step')");
            await WaitFor(left, "/pane-a-step", token);
            await Idle(window, token);
            Check(Find(Toolbar(a), "Back").IsEnabled && !Find(Toolbar(b), "Back").IsEnabled,
                "Each toolbar follows its own history even while another pane has focus.");
            Press(Find(Toolbar(a), "Back"));
            await WaitFor(left, "/panel-a", token);
            Check(window.Active == a && middle.Tab.Url == origin + "/panel-b" && right.Tab.Url == origin + "/panel-c",
                "Back goes to the correct pane and leaves its neighbours untouched.");

            window.PickNavigationTestTab(c);
            await MarkReloadProbe(left);
            await MarkReloadProbe(middle);
            await MarkReloadProbe(right);
            var originItem = Find(Toolbar(b), "Reload").ContextMenu!.Items.OfType<MenuItem>()
                .Single(item => Equals(item.Header, "Reload Page From Origin"));
            originItem.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await WaitForReloadProbe(middle, "/panel-b", token);
            Check(window.Active == b && await left.Execute("window.navigationReloadProbe") == "729" &&
                await right.Execute("window.navigationReloadProbe") == "729", "From Origin focuses and reloads its own pane.");
            await MarkReloadProbe(middle);
            Press(Find(Toolbar(b), "Reload"));
            await WaitForReloadProbe(left, "/panel-a", token);
            await WaitForReloadProbe(right, "/panel-c", token);
            Check(await middle.Execute("window.navigationReloadProbe") == "729",
                "A split toolbar's Reload Page keeps the picks when its pane takes focus.");
            window.Select(a, focus: false);

            prefs.KeepPeeksOpen = true;
            window.PeekLink(left, new Uri(origin + "/split-reload-peek"));
            var peek = window.FrontPeek ?? throw new InvalidOperationException("Missing split toolbar test Peek.");
            await WaitFor(peek, "/split-reload-peek", token);
            await MarkReloadProbe(peek);
            Press(Find(Toolbar(b), "Reload"));
            await WaitForReloadProbe(peek, "/split-reload-peek", token);
            Check(window.Active == b && window.FrontPeek == peek && await middle.Execute("window.navigationReloadProbe") == "729",
                "A Peek that stays in front still receives Reload after a split pane takes focus.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            window.Select(a, focus: false);

            Press(Find(Toolbar(c), "Close Tab"));
            await Idle(window, token);
            Check(space.Panes.SequenceEqual([b.Id, a.Id]) && !space.Tabs.Contains(c) && right.IsDisposed,
                "The toolbar closes one tab and keeps its siblings together.");

            prefs.SplitsOnDrop = false;
            prefs.AddressAbovePage = false;
            await Refresh();
            Check(Row(b).Rows == 2 && Part("PaneToolbar", b) == null,
                "Turning off row drops restores stacked titles. An address in the column disables per-pane toolbars.");
            window.HoverSplitPane(b);
            Press(Find(Controls(b), "Remove from Split View"));
            await Idle(window, token);
            Check(space.Splits.Count == 0 && space.Tabs.Count == 2 && window.Active == a && Part("SplitControls", a) == null,
                "Removing one page of a pair preserves both tabs and removes the controls.");

            prefs.AddressAbovePage = true;
            await Refresh();
            window.ExecuteCommand("split");
            await Idle(window, token);
            var blank = space.Tabs.Single(tab => tab.Url == Address.Blank);
            var blankToolbar = Toolbar(blank);
            var blankDoors = new[] { Find(blankToolbar, "Back"), Find(blankToolbar, "Forward"), Find(blankToolbar, "Reload") };
            Check(blankDoors.All(button => !button.IsEnabled && button.Opacity == blankDoors[0].Opacity) &&
                blankDoors[2].ContextMenu == null, "The blank split pane dims its three navigation buttons together.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.PaneToolbars, prefs.SplitControls, prefs.SplitsSideBySide, prefs.SplitsOnDrop,
                prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover,
                prefs.Narrowed, prefs.FloatingAddressOnClick, prefs.ShowFullAddress, prefs.ShowBack, prefs.ShowForward,
                prefs.ShowReload, prefs.KeepPeeksOpen) = before;
        }
    }
}
