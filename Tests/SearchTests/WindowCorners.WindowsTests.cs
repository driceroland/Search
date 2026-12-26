using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Shell;

namespace Search.Windows;

internal static partial class SmokeTest
{
    [StructLayout(LayoutKind.Sequential)]
    private struct FrameRect
    {
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowRect")] private static extern bool GetFrameRect(nint hwnd, out FrameRect bounds);
    [DllImport("user32.dll", EntryPoint = "GetWindowRgn")] private static extern int GetFrameRegion(nint hwnd, nint region);
    [DllImport("user32.dll", EntryPoint = "FindWindowExW", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern nint FindFrameWindow(nint parent, nint after, string? className, string title);
    [DllImport("user32.dll", EntryPoint = "GetWindow")] private static extern nint GetFrameWindow(nint hwnd, uint command);
    [DllImport("user32.dll", EntryPoint = "IsWindowVisible")] private static extern bool IsFrameVisible(nint hwnd);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetFrameWindowStyle(nint hwnd, int index);
    [DllImport("gdi32.dll", EntryPoint = "CreateRectRgn")] private static extern nint CreateFrameRegion(int x, int y, int right, int bottom);
    [DllImport("gdi32.dll", EntryPoint = "CreateRoundRectRgn")]
    private static extern nint CreateRoundFrameRegion(int x, int y, int right, int bottom, int width, int height);
    [DllImport("gdi32.dll", EntryPoint = "GetRgnBox")] private static extern int GetFrameRegionBounds(nint region, out FrameRect bounds);
    [DllImport("gdi32.dll", EntryPoint = "EqualRgn")] private static extern bool FrameRegionsEqual(nint first, nint second);
    [DllImport("gdi32.dll", EntryPoint = "DeleteObject")] private static extern bool DeleteFrameRegion(nint region);

    private static async Task ExerciseWindowCorners(App app, CancellationToken token)
    {
        var p = app.Prefs;
        var before = (p.Look, p.Sidebar, p.Layout, p.HideSidebarUntilHover, p.SquareFolded, p.InstantMotion, p.Glass);
        p.Look = Look.Dark;
        p.Layout = TabLayout.Sidebar;
        p.Sidebar = SidebarState.Full;
        p.HideSidebarUntilHover = p.Glass = false;
        p.SquareFolded = p.InstantMotion = true;
        var window = app.OpenWindow(new WindowSession { Width = 860, Height = 554 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -8000;
        try
        {
            window.Show();
            await Idle(window, token);
            var border = VisualChildren(window).OfType<Border>().Single(item =>
                AutomationProperties.GetAutomationId(item) == "WindowOutline");
            var chrome = WindowChrome.GetWindowChrome(window)!;
            var handle = new WindowInteropHelper(window).Handle;
            var radius = new CornerRadius(Design.WindowRadius);
            nint ShadowWindow()
            {
                for (nint candidate = 0; (candidate = FindFrameWindow(0, candidate, null, "Search window shadow")) != 0;)
                    if (GetFrameWindow(candidate, 4) == handle) return candidate; // GW_OWNER
                return 0;
            }
            void CheckShape(bool rounded)
            {
                Check(GetFrameRect(handle, out var bounds), "The native browser frame has a screen rectangle.");
                var region = CreateFrameRegion(0, 0, 0, 0);
                try
                {
                    if (!rounded)
                    {
                        Check(GetFrameRegion(handle, region) != 3 && !IsFrameVisible(ShadowWindow()),
                            "Square windows release their rounded region and replacement shadow.");
                        return;
                    }

                    var dpi = VisualTreeHelper.GetDpi(window);
                    var width = bounds.Right - bounds.Left;
                    var height = bounds.Bottom - bounds.Top;
                    var expected = CreateRoundFrameRegion(0, 0, width + 1, height + 1,
                        (int)Math.Round(2 * radius.TopLeft * dpi.DpiScaleX), (int)Math.Round(2 * radius.TopLeft * dpi.DpiScaleY));
                    try
                    {
                        Check(GetFrameRegion(handle, region) == 3 && FrameRegionsEqual(region, expected),
                            "The native window region matches the Search radius in device pixels.");
                        Check(GetFrameRegionBounds(region, out var regionBounds) == 3 &&
                            regionBounds.Left == 0 && regionBounds.Top == 0 &&
                            regionBounds.Right == width && regionBounds.Bottom == height,
                            "The native region reaches the outside outline on all four edges.");
                    }
                    finally { DeleteFrameRegion(expected); }

                    var cornerX = bounds.Left + (int)Math.Round(radius.TopLeft * 0.4 * dpi.DpiScaleX);
                    var cornerY = bounds.Top + (int)Math.Round(radius.TopLeft * 0.4 * dpi.DpiScaleY);
                    var cornerPoint = unchecked((int)((ushort)cornerX | ((uint)(ushort)cornerY << 16)));
                    Check(SendMessage(handle, 0x0084, 0, cornerPoint) == 13, // WM_NCHITTEST, HTTOPLEFT
                        "The rounded corner keeps a diagonal resize grip inside the visible curve.");

                    var shadow = ShadowWindow();
                    const int shadowStyles = 0x080800A0; // WS_EX_NOACTIVATE | WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT
                    Check(shadow != 0 && IsFrameVisible(shadow) &&
                        (GetFrameWindowStyle(shadow, -20) & shadowStyles) == shadowStyles &&
                        GetFrameRect(shadow, out var shadowBounds) && shadowBounds.Left < bounds.Left &&
                        shadowBounds.Top < bounds.Top && shadowBounds.Right > bounds.Right && shadowBounds.Bottom > bounds.Bottom,
                        "A click-through compositor surface covers the exterior of the rounded browser.");
                }
                finally { DeleteFrameRegion(region); }
            }
            void CheckFrame(bool rounded = true, bool glass = false)
            {
                var dpi = VisualTreeHelper.GetDpi(window);
                Check(border.IsVisible && !border.IsHitTestVisible && !border.Focusable &&
                    border.RenderSize == window.RenderSize && border.TranslatePoint(new Point(), window) == new Point(),
                    "The outer frame covers the browser without taking input from the page or resize handles.");
                Check(Math.Abs(border.BorderThickness.Left * dpi.DpiScaleX - 1) < 0.001 &&
                    Math.Abs(border.BorderThickness.Top * dpi.DpiScaleY - 1) < 0.001,
                    "The outline is one device pixel at the current display scale.");
                Check(border.CornerRadius == (rounded ? radius : new CornerRadius(0)),
                    "The outline follows the window's native silhouette.");
                Check(WindowChrome.GetWindowChrome(window) == chrome &&
                    (glass ? chrome.GlassFrameThickness == WindowChrome.GlassFrameCompleteThickness : chrome.GlassFrameThickness.Left > 0) &&
                    !window.AllowsTransparency &&
                    chrome.CaptionHeight == 0 && chrome.ResizeBorderThickness.Left == 6,
                    "The custom title bar keeps a compositor margin and its resize grips.");
                CheckShape(rounded);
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
            CheckFrame(rounded: false);
            CheckColor(0);
            Check(window.HasSquareCorners && border.CornerRadius == new CornerRadius(0),
                "The outline squares with a folded sidebar.");
            p.Sidebar = SidebarState.Full;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!window.HasSquareCorners, "Unfolding the column restores the original frame.");
            CheckFrame();
            window.WindowState = WindowState.Maximized;
            await Idle(window, token);
            Check(!border.IsVisible, "A maximized window has no inset stroke.");
            CheckShape(rounded: false);
            window.WindowState = WindowState.Normal;
            await Idle(window, token);
            CheckFrame();
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            Check(window.WindowFillsScreen && !border.IsVisible, "Full screen hides the outer frame.");
            CheckShape(rounded: false);
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            CheckFrame();
            p.Glass = true;
            window.RefreshPreferences();
            await Idle(window, token);
            CheckFrame(glass: window.GlassActive);
            p.Glass = false;
            window.RefreshPreferences();
            await Idle(window, token);
            CheckFrame();
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (p.Look, p.Sidebar, p.Layout, p.HideSidebarUntilHover, p.SquareFolded, p.InstantMotion, p.Glass) = before;
            app.PreferencesChanged();
        }
    }
}
