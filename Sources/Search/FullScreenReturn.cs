using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Shell;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private sealed record FullScreenFrame(Rect Normal, WindowState State, ResizeMode Resize,
        WindowChrome? Chrome, double MinWidth, double MinHeight);

    private FullScreenFrame? savedFullScreenFrame;
    private bool changingFullScreenFrame;
    private WindowState? stateBehindVideo;
    private bool videoKeepsBrowser;
    private long lastFullScreenReturn;
    internal bool WindowFillsScreen => fullScreen;
    internal bool WindowHasPageCard => stageCard.CornerRadius.TopLeft > 0;
    internal Window? FullScreenVideo => fullScreenVideo;

    private void InitFullScreen()
    {
        InitFullScreenMenuBar();
        fullScreenTimer.Tick += FullScreenTimerTick;
        PreviewMouseMove += (_, args) =>
        {
            if (fullScreenVideo == null && fullScreenPage != null)
                RevealFullScreenExit(args.GetPosition(this));
        };
        Activated += (_, _) =>
        {
            if (videoKeepsBrowser || fullScreenVideo == null || app.IsTest || Mouse.LeftButton == MouseButtonState.Pressed)
                return;
            var now = Environment.TickCount64;
            if (now - lastFullScreenReturn < 300) return;
            lastFullScreenReturn = now;
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (!closed && IsActive && !videoKeepsBrowser && fullScreenVideo?.IsVisible == true)
                    fullScreenVideo.Activate();
            });
        };
    }

    private bool FrontFullScreenPage(Tab tab)
    {
        if (fullScreenVideo == null || fullScreenPage?.Tab != tab) return false;
        if (fullScreenVideo.WindowState == WindowState.Minimized) fullScreenVideo.WindowState = WindowState.Normal;
        if (!app.IsTest) fullScreenVideo.Activate();
        return true;
    }

    private void CaptureFullScreen(WindowSession session)
    {
        // The size of an immersive window must never replace its restored size
        // in the session file, even when Search quits during a video.
        if (savedFullScreenFrame is not { } frame)
        {
            if (stateBehindVideo is { } state) session.Maximized = state == WindowState.Maximized;
            return;
        }
        session.Width = frame.Normal.Width;
        session.Height = frame.Normal.Height;
        session.Maximized = frame.State == WindowState.Maximized;
    }

    private void ToggleFullScreen()
    {
        if (fullScreenPage != null && (fullScreenVideo == null || !videoKeepsBrowser || !IsActive))
            EndPageFullScreen(requestExit: true);
        else if (fullScreen) LeaveWindowFullScreen();
        else EnterWindowFullScreen();
    }

    private void EndFullScreen()
    {
        if (fullScreenPage != null) EndPageFullScreen(requestExit: true);
        if (fullScreen) LeaveWindowFullScreen();
    }

    private void CloseFullScreen()
    {
        CloseFullScreenMenuBar();
        ResetFullScreenEscape();
        fullScreenTimer.Tick -= FullScreenTimerTick;
        if (fullScreenPage != null) EndPageFullScreen(requestExit: false);
    }

    private void EnterWindowFullScreen()
    {
        if (fullScreen || closed) return;
        var normal = RestoreBounds;
        if (normal.IsEmpty || normal.Width <= 0 || normal.Height <= 0)
            normal = new Rect(Left, Top, ActualWidth, ActualHeight);
        savedFullScreenFrame = new(normal, WindowState, ResizeMode, WindowChrome.GetWindowChrome(this), MinWidth, MinHeight);
        var screen = Forms.Screen.FromHandle(new WindowInteropHelper(this).Handle);
        fullScreen = true;
        ResetFullScreenEscape();
        changingFullScreenFrame = true;
        try
        {
            UpdateFoldCorners();
            WindowState = WindowState.Normal;
            WindowChrome.SetWindowChrome(this, null);
            ResizeMode = ResizeMode.NoResize;
            MinWidth = MinHeight = 0;
            CoverMonitor(this, screen);
        }
        finally { changingFullScreenFrame = false; }
        DrawChrome();
        RefreshFullScreenMenuBar();
        if (fullScreenPage == null && (!Prefs.LightsInFullScreen || barHidden)) ShowFullScreenMessage();
    }

    private void LeaveWindowFullScreen()
    {
        if (savedFullScreenFrame is not { } frame || closed) return;
        ResetFullScreenEscape();
        changingFullScreenFrame = true;
        try
        {
            WindowState = WindowState.Normal;
            MinWidth = frame.MinWidth;
            MinHeight = frame.MinHeight;
            ResizeMode = frame.Resize;
            WindowChrome.SetWindowChrome(this, frame.Chrome);
            if (PresentationSource.FromVisual(this) is HwndSource source)
            {
                // Reattaching WindowChrome puts its hit test ahead of the green light.
                source.RemoveHook(CaptionMessages);
                source.AddHook(CaptionMessages);
            }
            Left = frame.Normal.Left;
            Top = frame.Normal.Top;
            Width = frame.Normal.Width;
            Height = frame.Normal.Height;
            WindowState = frame.State;
            fullScreen = false;
            savedFullScreenFrame = null;
        }
        finally { changingFullScreenFrame = false; }
        DrawChrome();
        RefreshFullScreenMenuBar();
    }

    [DllImport("user32.dll", EntryPoint = "SetWindowPos")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetFullScreenBounds(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);

    private void CoverMonitor(Window window, Forms.Screen screen)
    {
        var bounds = screen.Bounds;
        // Coordinates are physical monitor pixels. Maximizing a WPF window
        // with custom chrome only fills the work area above the taskbar.
        if (!app.IsTest && SetFullScreenBounds(new WindowInteropHelper(window).Handle, IntPtr.Zero,
            bounds.Left, bounds.Top, bounds.Width, bounds.Height, 0x0004 | 0x0010)) return;
        var scale = VisualTreeHelper.GetDpi(window);
        window.Left = app.IsTest ? -30000 : bounds.X / scale.DpiScaleX;
        window.Top = app.IsTest ? -30000 : bounds.Y / scale.DpiScaleY;
        window.Width = bounds.Width / scale.DpiScaleX;
        window.Height = bounds.Height / scale.DpiScaleY;
    }
}
