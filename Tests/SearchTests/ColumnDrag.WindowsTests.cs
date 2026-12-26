using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseColumnDrag(App app, CancellationToken token)
    {
        const BindingFlags privateInstance = BindingFlags.Instance | BindingFlags.NonPublic;
        const uint nonClientLeftDown = 0x00A1, systemCommand = 0x0112;
        const int caption = 2, commandMask = 0xFFF0, maximize = 0xF030;
        var mouse = Mouse.PrimaryDevice;
        var inputSource = typeof(MouseDevice).GetField("_inputSource", privateInstance)!;
        var lastPosition = typeof(MouseDevice).GetField("_lastPosition", privateInstance)!;
        var setClickCount = typeof(MouseButtonEventArgs).GetProperty(nameof(MouseButtonEventArgs.ClickCount))!.GetSetMethod(true)!;
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.Narrowed, prefs.HideSidebarUntilHover,
            prefs.CompactTabStrip, prefs.HideNewTabButton, prefs.FloatingNewTab, prefs.ColumnStill, prefs.DoubleClickTitleBar,
            prefs.Welcomed, prefs.NewTabsPrivate, prefs.NewTabEveryTime, prefs.HomePage);
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 340;
        prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.CompactTabStrip = prefs.HideNewTabButton = prefs.FloatingNewTab = false;
        prefs.Welcomed = prefs.NewTabEveryTime = true;
        prefs.NewTabsPrivate = false;
        prefs.HomePage = "";
        try
        {
            await ExerciseLayout(TabLayout.Sidebar);
            await ExerciseLayout(TabLayout.AcrossTop);
        }
        finally
        {
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.Narrowed, prefs.HideSidebarUntilHover,
                prefs.CompactTabStrip, prefs.HideNewTabButton, prefs.FloatingNewTab, prefs.ColumnStill, prefs.DoubleClickTitleBar,
                prefs.Welcomed, prefs.NewTabsPrivate, prefs.NewTabEveryTime, prefs.HomePage) = saved;
        }

        async Task ExerciseLayout(TabLayout layout)
        {
            var sidebar = layout == TabLayout.Sidebar;
            prefs.Layout = layout;
            prefs.ColumnStill = prefs.DoubleClickTitleBar = false;
            var tab = new Tab { Name = "Gesture test tab" };
            var space = new Workspace { Tabs = [tab], ActiveId = tab.Id };
            var window = app.OpenWindow(new WindowSession { Width = 1080, Height = 720, SpaceId = space.Id, Spaces = [space] }, show: false);
            window.ShowActivated = window.ShowInTaskbar = false;
            window.WindowStartupLocation = WindowStartupLocation.Manual;
            window.Left = window.Top = -29000;
            var handle = new WindowInteropHelper(window).EnsureHandle();
            var commands = 0;
            var drags = 0;
            ColumnWindowSubclass subclass = (_, message, value, coordinates, _, _) =>
            {
                // Observe the native handoff before Windows can move or maximize the test window.
                if (message == nonClientLeftDown && value == caption) { drags++; return 0; }
                if (message == systemCommand && (value & commandMask) == maximize) { commands++; return 0; }
                return DefSubclassProc(handle, message, value, coordinates);
            };
            try
            {
                Check(SetWindowSubclass(handle, subclass, 1, 0), "The input probe is attached to its own test window.");
                window.Show();
                await Idle(window, token);
                window.UpdateLayout();
                Check(!window.IsActive, "The input probe leaves the offscreen window inactive.");

                Drag(EmptyArea(), expected: true);
                prefs.ColumnStill = true;
                Drag(EmptyArea(), expected: !sidebar);
                Drag(TitleArea(), expected: true);

                var count = space.Tabs.Count;
                await DoubleClick(TitleArea());
                Check(commands == 1 && space.Tabs.Count == count, $"The {layout} title band double-click uses the native maximize command.");

                prefs.DoubleClickTitleBar = true;
                await DoubleClick(EmptyArea());
                Check(commands == 2 && space.Tabs.Count == count,
                    $"An empty {layout} tab area uses the native maximize command with title-bar double-click enabled.");

                prefs.DoubleClickTitleBar = false;
                // In the horizontal strip, the same height is title bar above a tab and tab space after the plus.
                var empty = EmptyArea();
                if (!sidebar) empty.Y = TitleArea().Y;
                var hit = window.InputHitTest(empty);
                await DoubleClick(empty);
                Check(space.Tabs.Count == count + 1 && commands == 2,
                    $"An empty {layout} tab area opens a new tab with title-bar double-click disabled. " +
                    $"The hit at {empty} was {hit}, with {space.Tabs.Count - count} new tabs and {commands} maximize requests total.");
            }
            finally
            {
                _ = RemoveWindowSubclass(handle, subclass, 1);
                window.Close();
            }

            Point EmptyArea()
            {
                var tabs = VisualChildren(window).OfType<ScrollViewer>().Single(item => AutomationProperties.GetName(item) == "Tab list");
                var plus = VisualChildren(tabs).OfType<Button>().Single(item => AutomationProperties.GetName(item) == "New tab (Ctrl+T)");
                var parent = (DockPanel)VisualTreeHelper.GetParent(sidebar ? (Visual)plus.Parent : plus);
                var area = parent.Children.OfType<Grid>().Single();
                return PointIn(area);
            }

            Point TitleArea()
            {
                if (sidebar)
                {
                    var header = VisualChildren(window).OfType<DockPanel>().Single(item => item.Children.OfType<TrafficLights>().Any());
                    return PointIn(header.Children.OfType<Grid>().Last());
                }
                var row = VisualChildren(window).OfType<Button>().Single(item => AutomationProperties.GetName(item) == tab.Label);
                return row.TranslatePoint(new Point(row.ActualWidth / 2, -4), window);
            }

            Point PointIn(Grid target)
            {
                var point = target.TranslatePoint(new Point(target.ActualWidth / 2, target.ActualHeight / 2), window);
                Check(target == window.InputHitTest(point), $"The {layout} test point hits the intended drag area.");
                return point;
            }

            void Drag(Point point, bool expected)
            {
                var before = drags;
                Send(Mouse.MouseDownEvent, point, 1);
                Send(Mouse.PreviewMouseMoveEvent, new Point(point.X + 1, point.Y));
                Check(drags == before, $"A slight movement on {layout} stays a click.");
                var moved = new Point(point.X + SystemParameters.MinimumHorizontalDragDistance + 8, point.Y);
                Send(Mouse.PreviewMouseMoveEvent, moved);
                Send(Mouse.PreviewMouseUpEvent, moved, 1);
                Check(drags == before + (expected ? 1 : 0), $"The {layout} drag region requests a caption move only when enabled.");
            }

            async Task DoubleClick(Point point)
            {
                Send(Mouse.MouseDownEvent, point, 1);
                Send(Mouse.PreviewMouseUpEvent, point, 1);
                Send(Mouse.MouseDownEvent, point, 2);
                Send(Mouse.PreviewMouseUpEvent, point, 2);
                await Idle(window, token);
                window.UpdateLayout();
            }

            void Send(RoutedEvent route, Point point, int clicks = 0)
            {
                var target = (UIElement)window.InputHitTest(point)!;
                var source = PresentationSource.FromVisual(window)!;
                var position = source.CompositionTarget!.TransformToDevice.Transform(point);
                var originalSource = inputSource.GetValue(mouse);
                var originalPosition = lastPosition.GetValue(mouse);
                // WPF takes event coordinates from the mouse device rather than the routed args.
                var scopedSource = Activator.CreateInstance(inputSource.FieldType, privateInstance | BindingFlags.Public,
                    binder: null, args: [source], culture: null);
                try
                {
                    inputSource.SetValue(mouse, scopedSource);
                    lastPosition.SetValue(mouse, position);
                    MouseEventArgs args = clicks == 0 ? new MouseEventArgs(mouse, Environment.TickCount) :
                        new MouseButtonEventArgs(mouse, Environment.TickCount, MouseButton.Left);
                    if (args is MouseButtonEventArgs button) setClickCount.Invoke(button, [clicks]);
                    args.RoutedEvent = route;
                    target.RaiseEvent(args);
                }
                finally
                {
                    lastPosition.SetValue(mouse, originalPosition);
                    inputSource.SetValue(mouse, originalSource);
                }
            }
        }
    }

    private delegate nint ColumnWindowSubclass(nint handle, uint message, nint value, nint coordinates, nuint id, nuint data);

    [DllImport("comctl32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWindowSubclass(nint handle, ColumnWindowSubclass callback, nuint id, nuint data);

    [DllImport("comctl32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RemoveWindowSubclass(nint handle, ColumnWindowSubclass callback, nuint id);

    [DllImport("comctl32.dll")]
    private static extern nint DefSubclassProc(nint handle, uint message, nint value, nint coordinates);
}
