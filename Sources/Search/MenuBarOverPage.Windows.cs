using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const int FullScreenMenuBarHeight = 32;
    private const int MouseActivateMessage = 0x0021;
    private const int MouseNoActivate = 3;
    private readonly DispatcherTimer fullScreenMenuBarTimer = new(DispatcherPriority.Input)
    {
        Interval = TimeSpan.FromMilliseconds(50)
    };
    private HwndSource? fullScreenMenuBar;

    private bool CanShowFullScreenMenuBar =>
        !closed && fullScreen && fullScreenPage == null && IsVisible && WindowState != WindowState.Minimized;

    private void InitFullScreenMenuBar()
    {
        fullScreenMenuBarTimer.Tick += PollFullScreenMenuBar;
        Activated += (_, _) => RefreshFullScreenMenuBar();
        Deactivated += (_, _) => RefreshFullScreenMenuBar();
        IsVisibleChanged += (_, _) => RefreshFullScreenMenuBar();
        StateChanged += (_, _) => RefreshFullScreenMenuBar();
        SizeChanged += (_, _) => RefreshFullScreenMenuBar();
        LocationChanged += (_, _) => RefreshFullScreenMenuBar();
        DpiChanged += (_, _) => RefreshFullScreenMenuBar();
    }

    private void RefreshFullScreenMenuBar()
    {
        if (!CanShowFullScreenMenuBar || (!app.IsTest && !IsActive))
        {
            fullScreenMenuBarTimer.Stop();
            HideFullScreenMenuBar();
            return;
        }

        if (!app.IsTest) fullScreenMenuBarTimer.Start();
        if (fullScreenMenuBar?.RootVisual is not FrameworkElement surface) return;
        Design.Apply(surface, Prefs.Look);
        PositionFullScreenMenuBar();
    }

    private void CloseFullScreenMenuBar()
    {
        fullScreenMenuBarTimer.Stop();
        fullScreenMenuBarTimer.Tick -= PollFullScreenMenuBar;
        HideFullScreenMenuBar();
    }

    private void PollFullScreenMenuBar(object? sender, EventArgs args)
    {
        var owner = new WindowInteropHelper(this).Handle;
        // Foreground and hit HWNDs keep the reveal within this browser, its
        // monitor, and the active desktop, even over native web content.
        if (owner == 0 || MenuBarForegroundWindow() != owner ||
            !GetClientScreenOrigin(owner, out var origin) || !GetMenuBarCursorPosition(out var pointer))
        {
            HideFullScreenMenuBar();
            return;
        }

        var hit = MenuBarRootWindow(MenuBarWindowAtPoint(pointer), 2); // GA_ROOT excludes other owned windows.
        var onBrowser = hit == owner || (fullScreenMenuBar != null && hit == fullScreenMenuBar.Handle);
        UpdateFullScreenMenuBarPointer(onBrowser, pointer.Y - origin.Y);
    }

    private void UpdateFullScreenMenuBarPointer(bool onBrowser, int physicalY)
    {
        var scale = VisualTreeHelper.GetDpi(this).DpiScaleY;
        var height = fullScreenMenuBar == null ? 3 : FullScreenMenuBarHeight;
        if (!CanShowFullScreenMenuBar || !onBrowser || physicalY < 0 || physicalY >= Math.Ceiling(height * scale))
        {
            HideFullScreenMenuBar();
            return;
        }

        if (fullScreenMenuBar == null) PositionFullScreenMenuBar();
    }

    private FrameworkElement MakeFullScreenMenuBar()
    {
        var commands = new DockPanel { LastChildFill = false };
        var strip = new Border
        {
            Child = commands, Height = FullScreenMenuBarHeight, Padding = new Thickness(5, 1, 5, 1),
            BorderThickness = new Thickness(0, 0, 0, 1), UseLayoutRounding = true
        };
        AutomationProperties.SetName(strip, "Search full-screen commands");
        Design.Apply(strip, Prefs.Look);
        Design.Use(strip, Border.BackgroundProperty, "Ground");
        Design.Use(strip, Border.BorderBrushProperty, "Hairline");
        var name = Design.Text("Search");
        name.FontWeight = FontWeights.SemiBold;
        name.Margin = new Thickness(8, 0, 8, 0);
        commands.Children.Add(name);

        Add("Exit full screen", ToggleFullScreen, Dock.Right);
        Add("New tab", () => ExecuteCommand("newTab"));
        Add("Find on page", OpenFind);
        Add("Settings", OpenSettings);

        void Add(string title, Action run, Dock dock = Dock.Left)
        {
            var button = Design.Button(title, title, run);
            button.Focusable = false;
            DockPanel.SetDock(button, dock);
            commands.Children.Add(button);
        }

        return strip;
    }

    private void PositionFullScreenMenuBar()
    {
        var owner = new WindowInteropHelper(this).Handle;
        var scale = VisualTreeHelper.GetDpi(this).DpiScaleY;
        var height = (int)Math.Ceiling(FullScreenMenuBarHeight * scale);
        if (!GetClientScreenOrigin(owner, out var origin) ||
            !GetMenuBarClientRect(owner, out var rect) || rect.Right <= 0)
        {
            HideFullScreenMenuBar();
            return;
        }

        // A separate HWND puts this surface above browser content even if the
        // web control has native airspace. It can cover the page at its current size.
        fullScreenMenuBar ??= new HwndSource(new HwndSourceParameters("Search full-screen commands")
        {
            ParentWindow = owner,
            WindowStyle = unchecked((int)0x80000000), // WS_POPUP, owned by the browser HWND.
            ExtendedWindowStyle = 0x08000000 | 0x00000080, // WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW.
            HwndSourceHook = FullScreenMenuBarMessages,
            PositionX = origin.X, PositionY = origin.Y, Width = rect.Right, Height = height
        }) { RootVisual = MakeFullScreenMenuBar() };
        if (!SetFullScreenBounds(fullScreenMenuBar.Handle, 0, origin.X, origin.Y, rect.Right, height,
            0x0010 | 0x0040)) // SWP_NOACTIVATE | SWP_SHOWWINDOW.
        {
            HideFullScreenMenuBar();
            return;
        }

        var margin = new Thickness(0, Prefs.FullScreenMenuBarInset(height / scale), 0, 0);
        if (root.Margin != margin) root.Margin = margin;
    }

    private static nint FullScreenMenuBarMessages(nint window, int message, nint value, nint coordinates, ref bool handled)
    {
        // Keep the browser active while letting the command strip receive the click.
        if (message != MouseActivateMessage) return 0;
        handled = true;
        return MouseNoActivate;
    }

    private void HideFullScreenMenuBar()
    {
        if (fullScreenMenuBar is not { } menuBar) return;
        fullScreenMenuBar = null;
        menuBar.Dispose();
        root.Margin = default;
    }

    private static bool GetClientScreenOrigin(nint window, out ScreenPoint point)
    {
        point = default;
        return ClientToScreen(window, ref point);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ScreenPoint { public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MenuBarRect { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool ClientToScreen(nint window, ref ScreenPoint point);

    [DllImport("user32.dll", EntryPoint = "GetClientRect")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetMenuBarClientRect(nint window, out MenuBarRect rect);

    [DllImport("user32.dll", EntryPoint = "GetCursorPos")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetMenuBarCursorPosition(out ScreenPoint point);

    [DllImport("user32.dll", EntryPoint = "GetForegroundWindow")]
    private static extern nint MenuBarForegroundWindow();

    [DllImport("user32.dll", EntryPoint = "WindowFromPoint")]
    private static extern nint MenuBarWindowAtPoint(ScreenPoint point);

    [DllImport("user32.dll", EntryPoint = "GetAncestor")]
    private static extern nint MenuBarRootWindow(nint window, uint flags);
}
