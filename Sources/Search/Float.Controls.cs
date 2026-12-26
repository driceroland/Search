using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Shell;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed class FloatingVideo : Window
{
    private readonly BrowserWindow browser;
    private readonly App app;
    private readonly TabPage.Movie movie;
    private readonly Grid layer = new() { Background = Brushes.Black, ClipToBounds = true };
    private readonly Grid chrome = new();
    private readonly Border cover = new() { Background = Brushes.Black, IsHitTestVisible = false };
    private readonly StackPanel transport = new()
    {
        Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center,
        VerticalAlignment = VerticalAlignment.Center
    };
    private readonly ProgressBar progress = new()
    {
        Minimum = 0, Maximum = 1, Height = 3, BorderThickness = new Thickness(0),
        VerticalAlignment = VerticalAlignment.Bottom, IsHitTestVisible = false
    };
    private readonly Button play, skip, tuck;
    private FloatFrame? beforeTuck;
    private bool released, twoFingers;
    private HwndSource? host;

    internal FloatingVideo(BrowserWindow browser, App app, TabPage.Movie movie)
    {
        this.app = app;
        this.browser = browser;
        this.movie = movie;
        Title = movie.Meeting ? "Search — Google Meet" : "Search — Floating video";
        Icon = browser.Icon;
        ShowActivated = false;
        Topmost = !app.IsTest;
        ShowInTaskbar = false;
        Background = Brushes.Black;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.CanResize;
        WindowStartupLocation = WindowStartupLocation.Manual;
        WindowChrome.SetWindowChrome(this, new WindowChrome
        {
            ResizeBorderThickness = new Thickness(7), CaptionHeight = 0,
            GlassFrameThickness = new Thickness(0), UseAeroCaptionButtons = false, CornerRadius = new CornerRadius(14)
        });
        Design.Apply(this, Look.Dark);
        MinimumSize();
        Content = layer;
        layer.Children.Add(cover);
        var screen = Forms.Screen.FromHandle(new WindowInteropHelper(browser).Handle);
        var area = Area(screen, browser);
        var initial = movie.Meeting ? new FloatFrame(0, 0, 420, 330) : new FloatFrame(0, 0, 440, 247.5);
        var spot = initial.Corner(area, 1, 1, 24);
        if (!movie.Meeting && !movie.Page.Tab.Private && app.Prefs.FloatFrame is { } saved)
        {
            foreach (var monitor in Forms.Screen.AllScreens)
            {
                var bounds = Area(monitor, browser);
                if (saved.Fits(bounds)) { spot = saved.Kept(bounds); break; }
            }
        }
        SetFrame(app.IsTest ? spot with { X = -30000, Y = -30000 } : spot);

        // Hit-test only the browser's own transport controls over a video.
        // Meet keeps the live page and its normal in-call controls instead.
        var drag = new Border
        {
            Background = Brushes.Transparent, IsManipulationEnabled = !movie.Meeting,
            VerticalAlignment = movie.Meeting ? VerticalAlignment.Top : VerticalAlignment.Stretch
        };
        if (movie.Meeting) drag.Height = 45;
        drag.MouseLeftButtonDown += (_, e) =>
        {
            if (e.ClickCount == 2 && !movie.Meeting) { ToggleTuck(); return; }
            if (e.LeftButton != MouseButtonState.Pressed || app.IsTest) return;
            try { DragMove(); }
            catch (InvalidOperationException) { return; }
            if (!released) { SetFrame(Frame.Kept(WorkArea)); Remember(); }
        };
        drag.ManipulationStarting += (_, e) =>
        {
            twoFingers = false;
            e.Mode = ManipulationModes.Translate;
            e.ManipulationContainer = this;
        };
        drag.ManipulationDelta += (_, e) => twoFingers |= e.Manipulators.Count() >= 2;
        drag.ManipulationCompleted += (_, e) =>
        {
            if (!twoFingers || !app.Prefs.FloatFlicks || app.IsTest) return;
            var move = e.TotalManipulation.Translation;
            if (move.Length >= 36) { SetFrame(Frame.Corner(WorkArea, move.X, move.Y)); Remember(); }
        };
        layer.Children.Add(drag);

        Button Command(string glyph, string title, Action run, bool icon = true)
        {
            var button = Design.Button(icon ? Design.Icon(glyph, "Ink", 13) : Design.Text(glyph, "Ink", 12), title, run);
            button.Background = new SolidColorBrush(Color.FromArgb(188, 21, 21, 21));
            button.Padding = new Thickness(0);
            button.Margin = new Thickness(4);
            button.Width = button.Height = 30;
            button.Tag = new CornerRadius(15);
            return button;
        }
        var close = Command("\uE711", "Close floating video", () => browser.LandVideo());
        tuck = Command("\uE921", "Minimize the floating video", ToggleTuck);
        var left = new StackPanel
        {
            Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(10)
        };
        left.Children.Add(close);
        left.Children.Add(tuck);
        chrome.Children.Add(left);
        var back = Command("\uE8A7", "Back to tab", () => browser.LandVideo(visit: true));
        back.HorizontalAlignment = HorizontalAlignment.Right;
        back.VerticalAlignment = VerticalAlignment.Top;
        back.Margin = new Thickness(14);
        chrome.Children.Add(back);

        var rewind = Command("↶ 15", "Back 15 seconds", () => _ = browser.RefreshMovie("back"), false);
        var forward = Command("15 ↷", "Forward 15 seconds", () => _ = browser.RefreshMovie("forward"), false);
        play = Command("\uE769", "Pause", () => _ = browser.RefreshMovie("playPause"));
        play.Width = play.Height = 44;
        play.Tag = new CornerRadius(22);
        rewind.Width = forward.Width = 46;
        transport.Children.Add(rewind);
        transport.Children.Add(play);
        transport.Children.Add(forward);
        chrome.Children.Add(transport);
        skip = Command("Skip Ad", "Skip Ad", () => _ = browser.RefreshMovie("skip"), false);
        skip.Margin = new Thickness(14);
        skip.Width = 75;
        skip.HorizontalAlignment = HorizontalAlignment.Right;
        skip.VerticalAlignment = VerticalAlignment.Bottom;
        chrome.Children.Add(skip);
        chrome.Children.Add(progress);
        layer.Children.Add(chrome);
        MouseEnter += (_, _) => Reveal();
        MouseLeave += (_, _) => Reveal();
        IsKeyboardFocusWithinChanged += (_, _) => Reveal();
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape || e.Key == Key.P && Keyboard.Modifiers == (ModifierKeys.Control | ModifierKeys.Shift))
            {
                e.Handled = true;
                browser.LandVideo();
            }
            else if (!movie.Meeting && Keyboard.Modifiers == ModifierKeys.None && Keyboard.FocusedElement is not Button &&
                e.Key is Key.Space or Key.Left or Key.Right)
            {
                e.Handled = true;
                if (!e.IsRepeat || e.Key != Key.Space)
                    _ = browser.RefreshMovie(e.Key == Key.Space ? "playPause" : e.Key == Key.Left ? "back" : "forward");
            }
        };
        SourceInitialized += (_, _) =>
        {
            host = (HwndSource)PresentationSource.FromVisual(this);
            host.AddHook(Resize);
        };
        Closed += (_, _) => { if (!released) browser.LandVideo(); };
        UpdateControls(movie);
    }

    private void Reveal()
    {
        var visible = IsMouseOver || IsKeyboardFocusWithin;
        chrome.Opacity = visible ? 1 : 0;
        chrome.IsHitTestVisible = visible;
    }

    private static FloatFrame Area(Forms.Screen screen, Window window)
    {
        var dpi = VisualTreeHelper.GetDpi(window);
        var area = screen.WorkingArea;
        return new(area.Left / dpi.DpiScaleX, area.Top / dpi.DpiScaleY,
            area.Width / dpi.DpiScaleX, area.Height / dpi.DpiScaleY);
    }

    private FloatFrame Frame => new(Left, Top, Width, Height);
    private FloatFrame WorkArea => Area(Forms.Screen.FromHandle(new WindowInteropHelper(this).Handle), this);

    private void SetFrame(FloatFrame frame)
    {
        Width = frame.Width;
        Height = frame.Height;
        Left = frame.X;
        Top = frame.Y;
    }

    private void Remember()
    {
        if (movie.Meeting || movie.Page.Tab.Private || app.IsTest || !IsLoaded) return;
        var spot = beforeTuck ?? Frame;
        if (!spot.Fits(WorkArea)) return;
        app.Prefs.FloatFrame = spot;
        app.Dirty();
    }

    private void MinimumSize()
    {
        MinWidth = movie.Meeting ? 240 : beforeTuck == null ? 260 : 220;
        MinHeight = movie.Meeting ? 180 : beforeTuck == null ? 146 : 90;
        if (movie.Meeting) MaxHeight = MaxWidth = 800;
    }

    private void ToggleTuck()
    {
        if (beforeTuck == null && !app.Prefs.FloatMinimizes || movie.Meeting) return;
        var restore = beforeTuck;
        beforeTuck = restore == null ? Frame : null;
        MinimumSize();
        var spot = restore ?? Frame.Tuck(WorkArea);
        SetFrame(app.IsTest ? spot with { X = -30000, Y = -30000 } : spot.Kept(WorkArea));
        var title = beforeTuck == null ? "Minimize the floating video" : "Restore the floating video";
        tuck.Content = Design.Icon(beforeTuck == null ? "\uE921" : "\uE710", "Ink", 13);
        AutomationProperties.SetName(tuck, title);
        tuck.ToolTip = title;
        UpdateControls(movie);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Bounds { internal int Left, Top, Right, Bottom; }

    private IntPtr Resize(IntPtr hwnd, int message, IntPtr edge, IntPtr data, ref bool handled)
    {
        const int sizing = 0x214, exitSizeMove = 0x232;
        if (message == exitSizeMove) Remember();
        if (movie.Meeting || message != sizing || edge.ToInt32() is < 1 or > 8) return IntPtr.Zero;
        var proposed = Marshal.PtrToStructure<Bounds>(data);
        FloatEdge[] edges = [FloatEdge.Left, FloatEdge.Right, FloatEdge.Top, FloatEdge.TopLeft, FloatEdge.TopRight,
            FloatEdge.Bottom, FloatEdge.BottomLeft, FloatEdge.BottomRight];
        var handle = edges[edge.ToInt32() - 1];
        var dpi = VisualTreeHelper.GetDpi(this);
        var dx = (proposed.Right - proposed.Left) / dpi.DpiScaleX - Width;
        var dy = (proposed.Bottom - proposed.Top) / dpi.DpiScaleY - Height;
        if (handle is FloatEdge.Left or FloatEdge.TopLeft or FloatEdge.BottomLeft) dx = -dx;
        if (handle is FloatEdge.Top or FloatEdge.TopLeft or FloatEdge.TopRight) dy = -dy;
        var room = WorkArea;
        var size = beforeTuck != null ? Frame : Frame.Resize(handle, dx, dy,
            Math.Min(room.Width, room.Height * Width / Height));
        Marshal.StructureToPtr(new Bounds
        {
            Left = (int)Math.Round(size.X * dpi.DpiScaleX), Top = (int)Math.Round(size.Y * dpi.DpiScaleY),
            Right = (int)Math.Round((size.X + size.Width) * dpi.DpiScaleX),
            Bottom = (int)Math.Round((size.Y + size.Height) * dpi.DpiScaleY)
        }, data, false);
        handled = true;
        return new IntPtr(1);
    }

    internal void UpdateControls(TabPage.Movie current)
    {
        cover.Visibility = current.HasPicture ? Visibility.Collapsed : Visibility.Visible;
        if (beforeTuck != null && !app.Prefs.FloatMinimizes) ToggleTuck();
        tuck.Visibility = !movie.Meeting && app.Prefs.FloatMinimizes ? Visibility.Visible : Visibility.Collapsed;
        transport.Visibility = !movie.Meeting && beforeTuck == null ? Visibility.Visible : Visibility.Collapsed;
        var title = current.Playing ? "Pause" : "Play";
        if (!Equals(play.ToolTip, title))
        {
            play.ToolTip = title;
            AutomationProperties.SetName(play, title);
            play.Content = Design.Icon(current.Playing ? "\uE769" : "\uE768", "Ink", 17);
        }
        skip.Visibility = current.SkipAd && beforeTuck == null ? Visibility.Visible : Visibility.Collapsed;
        progress.Visibility = current.Progress > 0 && beforeTuck == null ? Visibility.Visible : Visibility.Collapsed;
        progress.Value = Math.Clamp(current.Progress, 0, 1);
        Reveal();
    }

    internal void Open()
    {
        Show();
        movie.Page.PresentMovie(layer, movie.Meeting, () => browser.LandVideo());
    }

    internal void ReleaseMovie()
    {
        if (released) return;
        released = true;
        Remember();
        if (host is { IsDisposed: false }) host.RemoveHook(Resize);
        movie.Page.ReturnMovie(layer);
        if (IsVisible) Close();
    }
}
