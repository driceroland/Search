using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Shell;

namespace Search.Windows;

internal static partial class SmokeTest
{
    [DllImport("dwmapi.dll", EntryPoint = "DwmGetWindowAttribute")]
    private static extern int GetFrameAttribute(IntPtr handle, int attribute, out int value, int length);

    private static async Task ExerciseWindowCorners(App app, CancellationToken token)
    {
        var p = app.Prefs;
        var before = (p.Look, p.Sidebar, p.Layout, p.HideSidebarUntilHover, p.SquareFolded, p.InstantMotion);
        p.Look = Look.Dark;
        p.Layout = TabLayout.Sidebar;
        p.Sidebar = SidebarState.Full;
        p.HideSidebarUntilHover = false;
        p.SquareFolded = p.InstantMotion = true;
        var window = app.OpenWindow(new WindowSession { Width = 860, Height = 554 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        try
        {
            window.Show();
            await Idle(window, token);
            var border = VisualChildren(window).OfType<Border>().Single(item =>
                AutomationProperties.GetAutomationId(item) == "WindowOutline");
            var chrome = WindowChrome.GetWindowChrome(window)!;
            var radius = border.CornerRadius;
            void CheckFrame()
            {
                var dpi = VisualTreeHelper.GetDpi(window);
                Check(border.IsVisible && !border.IsHitTestVisible && !border.Focusable &&
                    border.RenderSize == window.RenderSize && border.TranslatePoint(new Point(), window) == new Point(),
                    "The outer frame covers the browser without taking input from the page or resize handles.");
                Check(Math.Abs(border.BorderThickness.Left * dpi.DpiScaleX - 1) < 0.001 &&
                    Math.Abs(border.BorderThickness.Top * dpi.DpiScaleY - 1) < 0.001,
                    "The outline is one device pixel at the current display scale.");
                Check(WindowChrome.GetWindowChrome(window) == chrome && chrome.GlassFrameThickness.Left > 0 &&
                    chrome.CaptionHeight == 0 && chrome.ResizeBorderThickness.Left == 6,
                    "The custom title bar keeps a compositor margin and its resize grips.");
                var handle = new WindowInteropHelper(window).Handle;
                Check(GetFrameAttribute(handle, 1, out var enabled, sizeof(int)) == 0 && enabled != 0,
                    "Windows is rendering the non-client area for the native window shadow.");
            }
            void CheckColor(byte channel)
            {
                Check(SystemParameters.HighContrast ? border.BorderBrush == SystemColors.WindowTextBrush :
                    border.BorderBrush is SolidColorBrush brush && brush.Color.R == channel && brush.Color.A is > 0 and < 255,
                    "The outline follows light, dark and high contrast colors.");
            }

            CheckFrame();
            CheckColor(255);
            p.Look = Look.Light;
            p.Sidebar = SidebarState.Hidden;
            window.RefreshPreferences();
            await Idle(window, token);
            CheckFrame();
            CheckColor(0);
            Check(window.HasSquareCorners && border.CornerRadius == new CornerRadius(0),
                "The outline squares with a folded sidebar.");
            p.Sidebar = SidebarState.Full;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!window.HasSquareCorners && border.CornerRadius == radius,
                "Unfolding the column restores the original frame.");
            window.WindowState = WindowState.Maximized;
            await Idle(window, token);
            Check(!border.IsVisible, "A maximized window has no inset stroke.");
            window.WindowState = WindowState.Normal;
            await Idle(window, token);
            CheckFrame();
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            Check(window.WindowFillsScreen && !border.IsVisible, "Full screen hides the outer frame.");
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            CheckFrame();
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (p.Look, p.Sidebar, p.Layout, p.HideSidebarUntilHover, p.SquareFolded, p.InstantMotion) = before;
            app.PreferencesChanged();
        }
    }
}
