using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Shell;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal static partial class SmokeTest
{
    [StructLayout(LayoutKind.Sequential)]
    private struct FrameRect
    {
        public int Left, Top, Right, Bottom;
    }

    [DllImport("user32.dll")] private static extern bool GetClientRect(nint hwnd, out FrameRect bounds);
    [DllImport("user32.dll")] private static extern int GetWindowRgn(nint hwnd, nint region);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetFrameStyle(nint hwnd, int index);
    [DllImport("user32.dll", EntryPoint = "PostMessageW")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool PostCaptionMessage(nint hwnd, uint message, nint hit, nint point);
    [DllImport("dwmapi.dll")]
    private static extern int DwmGetWindowAttribute(nint hwnd, int attribute, out int value, int size);
    [DllImport("gdi32.dll")] private static extern nint CreateRectRgn(int x, int y, int right, int bottom);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(nint handle);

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
            var handle = new WindowInteropHelper(window).Handle;
            var chrome = WindowChrome.GetWindowChrome(window)!;
            var restored = window.RestoreBounds;

            void CheckFrame(bool rounded, bool fullScreen = false)
            {
                var region = CreateRectRgn(0, 0, 0, 0);
                try { Check(GetWindowRgn(handle, region) == 0, "The browser leaves its window region to DWM."); }
                finally { DeleteObject(region); }

                const int caption = 0x00C00000, thickFrame = 0x00040000;
                var style = GetFrameStyle(handle, -16);
                Check((style & caption) == 0 && ((style & thickFrame) != 0) != fullScreen,
                    "The browser has a native resize frame without legacy caption buttons.");
                Check(!window.AllowsTransparency && (fullScreen
                    ? WindowChrome.GetWindowChrome(window) == null
                    : WindowChrome.GetWindowChrome(window) == chrome && chrome.GlassFrameThickness.Left != 0 &&
                        chrome.CaptionHeight == 0 && !chrome.UseAeroCaptionButtons && chrome.ResizeBorderThickness.Left == 6),
                    "The normal window keeps compositor chrome and resize grips.");
                Check(DwmGetWindowAttribute(handle, 1, out var rendered, sizeof(int)) == 0 &&
                    (rendered != 0) != fullScreen, "DWM draws the normal window frame and drops it in full screen.");
                if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
                    Check(DwmGetWindowAttribute(handle, 33, out var value, sizeof(int)) == 0 && value == (rounded ? 2 : 1),
                        "The native corner preference follows the window state.");
            }

            void CheckMaximized()
            {
                var work = Forms.Screen.FromHandle(handle).WorkingArea;
                var origin = window.PointToScreen(new Point());
                Check(GetClientRect(handle, out var client) && origin == new Point(work.Left, work.Top) &&
                    client.Right == work.Width && client.Bottom == work.Height,
                    $"The maximized client fills the monitor work area ({origin}, {client.Right}x{client.Bottom}, {work}).");
                var close = VisualChildren(window).OfType<TrafficLightButton>().FirstOrDefault(button =>
                    button.IsVisible && AutomationProperties.GetName(button) == "Close");
                var surface = (Grid)window.Content;
                Check(close != null && window.WindowState == WindowState.Maximized && !window.GlassActive &&
                    surface.Background is SolidColorBrush brush && brush.Color.R is Design.DarkFrame or Design.DarkGround,
                    "Maximized uses Search's caption controls and an opaque dark frame.");
                CheckFrame(rounded: false);
            }

            async Task ClickGreen(string name, bool releaseInside = true)
            {
                var button = VisualChildren(window).OfType<TrafficLightButton>().Single(item =>
                    item.IsVisible && AutomationProperties.GetName(item) == name);
                var center = button.PointToScreen(new Point(button.ActualWidth / 2, button.ActualHeight / 2));
                static nint Pack(Point point) => (nint)((uint)(ushort)(short)point.X | (uint)(ushort)(short)point.Y << 16);
                var release = releaseInside ? center : button.PointToScreen(new Point(button.ActualWidth + 4, button.ActualHeight + 4));
                Check(SendMessage(handle, 0x0084, 0, Pack(center)) == 9, "The green light advertises its native Snap hit target.");
                Check(PostCaptionMessage(handle, 0x00A1, 9, Pack(center)) && PostCaptionMessage(handle, 0x00A2, 9, Pack(release)),
                    "Windows accepted the green light press and release messages.");
                await Idle(window, token);
            }

            CheckFrame(rounded: true);
            p.Sidebar = SidebarState.Hidden;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(window.HasSquareCorners, "A folded sidebar can request square corners.");
            CheckFrame(rounded: false);
            p.Sidebar = SidebarState.Full;
            p.Glass = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!window.HasSquareCorners, "Unfolding the column restores the original corner preference.");
            CheckFrame(rounded: true);

            var snapAvailable = OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000);
            if (snapAvailable)
            {
                await ClickGreen("Maximize", releaseInside: false);
                Check(window.WindowState == WindowState.Normal, "Releasing outside the green light cancels the click.");
                await ClickGreen("Maximize");
            }
            else window.WindowState = WindowState.Maximized;
            await Idle(window, token);
            CheckMaximized();
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            var saved = window.Capture();
            Check(window.WindowFillsScreen && saved.Maximized &&
                saved.Width == restored.Width && saved.Height == restored.Height, "Full screen preserves the maximized window's restored size.");
            CheckFrame(rounded: false, fullScreen: true);
            window.ExecuteCommand("fullscreen");
            await Idle(window, token);
            CheckMaximized();
            if (snapAvailable) await ClickGreen("Restore");
            else window.WindowState = WindowState.Normal;
            await Idle(window, token);
            Check(window.RestoreBounds == restored, "Restoring from maximize returns the normal window bounds.");
            CheckFrame(rounded: true);
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (p.Look, p.Sidebar, p.Layout, p.HideSidebarUntilHover, p.SquareFolded, p.InstantMotion, p.Glass) = before;
            app.PreferencesChanged();
        }
    }
}
