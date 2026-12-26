using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Shell;

namespace Search.Windows;

internal sealed class WindowCorners
{
    private const int RenderingPolicy = 2;
    private const int CornerPreference = 33;
    private const int BorderColor = 34;
    private const int NoSystemBorder = -2; // DWMWA_COLOR_NONE
    private const int WindowPositionChanged = 0x0047;
    private const int NonClientHitTest = 0x0084;
    private const int NonClientDestroy = 0x0082;
    private const int ComplexRegion = 3;
    private const uint NoSize = 0x0001, NoMove = 0x0002, KeepZOrder = 0x0004,
        NoActivate = 0x0010, ShowWindow = 0x0040, HideWindow = 0x0080;
    private readonly Window window;
    private readonly WindowChrome frame;
    private readonly double radius;
    private readonly double resize;
    private readonly bool customCorners;
    private readonly Border outline = new() { IsHitTestVisible = false, Focusable = false };
    private readonly SubclassProc frameMessage;
    private HwndSource? host;
    private Shadow? shadow;
    private (int Width, int Height, int DiameterX, int DiameterY) shape;
    private DpiScale dpi;
    private bool syncing;
    private bool dark;
    private bool fullScreen;
    internal bool Square { get; private set; }

    internal WindowCorners(Window window, Grid surface, double resize, double radius, bool dark, bool customCorners = false)
    {
        this.window = window;
        this.radius = radius;
        this.resize = resize;
        this.dark = dark;
        this.customCorners = customCorners;
        frameMessage = FrameMessage;
        frame = new WindowChrome
        {
            CaptionHeight = 0, ResizeBorderThickness = new Thickness(resize),
            GlassFrameThickness = new Thickness(1), UseAeroCaptionButtons = false,
            CornerRadius = new CornerRadius(customCorners ? 0 : radius)
        };
        WindowChrome.SetWindowChrome(window, frame);
        AutomationProperties.SetAutomationId(outline, "WindowOutline");
        Panel.SetZIndex(outline, int.MaxValue);
        surface.Children.Add(outline);
        window.SourceInitialized += (_, _) =>
        {
            host = HwndSource.FromHwnd(new WindowInteropHelper(window).Handle);
            // Give the curved grip a chance before WindowChrome handles its
            // rectangular band, including when its frame is restored.
            if (customCorners && host is { } source) SetWindowSubclass(source.Handle, frameMessage, 0, 0);
            SystemParameters.StaticPropertyChanged += OnSystemChanged;
            SetScale(VisualTreeHelper.GetDpi(window));
            ApplyFrame();
        };
        window.DpiChanged += (_, e) =>
        {
            SetScale(e.NewDpi);
            SyncShape();
        };
        window.Activated += (_, _) => RefreshInk();
        window.Deactivated += (_, _) => RefreshInk();
        window.StateChanged += (_, _) => ApplyFrame();
        window.Closed += (_, _) =>
        {
            SystemParameters.StaticPropertyChanged -= OnSystemChanged;
            host = null;
            shadow?.Dispose();
        };
    }

    private void OnSystemChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName == nameof(SystemParameters.HighContrast)) SetInk();
    }

    internal void Update(bool square, bool fullScreen, bool dark)
    {
        if (Square == square && this.fullScreen == fullScreen && this.dark == dark) return;
        if (!customCorners && Square != square) frame.CornerRadius = new CornerRadius(square ? 0 : radius);
        Square = square;
        this.fullScreen = fullScreen;
        this.dark = dark;
        ApplyFrame();
    }

    private void ApplyFrame()
    {
        if (host is not { IsDisposed: false } source) return;
        var normal = !fullScreen && window.WindowState == WindowState.Normal;
        outline.Visibility = normal ? Visibility.Visible : Visibility.Collapsed;
        SetInk();

        if (normal) Set(RenderingPolicy, 2); // DWMNCRP_ENABLED
        var nativeRound = normal && !Square && !customCorners && OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000);
        if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
        {
            Set(CornerPreference, nativeRound ? 2 : 1); // DWMWCP_ROUND / DWMWCP_DONOTROUND
            Set(BorderColor, NoSystemBorder);
        }
        var outlineRadius = nativeRound ? 8 : 0.0;
        if (normal && !Square && customCorners) outlineRadius = radius;
        outline.CornerRadius = new CornerRadius(outlineRadius);
        SyncShape();

        void Set(int attribute, int value) =>
            _ = DwmSetWindowAttribute(source.Handle, attribute, ref value, sizeof(int));
    }

    private void SetScale(DpiScale dpi)
    {
        this.dpi = dpi;
        outline.BorderThickness = new Thickness(1 / dpi.DpiScaleX, 1 / dpi.DpiScaleY, 1 / dpi.DpiScaleX, 1 / dpi.DpiScaleY);
    }

    private void RefreshInk()
    {
        SetInk();
        SyncShape();
    }

    private bool Rounded => !fullScreen && !Square && window.WindowState == WindowState.Normal &&
        WindowChrome.GetWindowChrome(window) == frame;

    private nint FrameMessage(nint hwnd, uint message, nint wParam, nint lParam, nuint id, nuint data)
    {
        if (message == NonClientHitTest && shape.Width != 0 && Rounded && resize > 0 &&
            (window.ResizeMode is ResizeMode.CanResize or ResizeMode.CanResizeWithGrip) &&
            GetWindowRect(hwnd, out var bounds))
        {
            int x = unchecked((short)(long)lParam) - bounds.Left;
            int y = unchecked((short)((long)lParam >> 16)) - bounds.Top;
            double radiusX = shape.DiameterX / 2.0, radiusY = shape.DiameterY / 2.0;
            var left = x < shape.Width / 2;
            var top = y < shape.Height / 2;
            var dx = radiusX - (left ? x + 0.5 : shape.Width - x - 0.5);
            var dy = radiusY - (top ? y + 0.5 : shape.Height - y - 0.5);
            var innerX = Math.Max(0.5, radiusX - resize * dpi.DpiScaleX);
            var innerY = Math.Max(0.5, radiusY - resize * dpi.DpiScaleY);
            if (x >= 0 && x < shape.Width && y >= 0 && y < shape.Height && dx > 0 && dy > 0 &&
                dx * dx / (innerX * innerX) + dy * dy / (innerY * innerY) >= 1)
            {
                var target = window.InputHitTest(window.PointFromScreen(new Point(x + bounds.Left, y + bounds.Top)));
                if (target == null || !WindowChrome.GetIsHitTestVisibleInChrome(target))
                    return (top, left) switch
                    {
                        (true, true) => 13, // HTTOPLEFT
                        (true, false) => 14, // HTTOPRIGHT
                        (false, true) => 16, // HTBOTTOMLEFT
                        _ => 17 // HTBOTTOMRIGHT
                    };
            }
        }
        if (message == NonClientDestroy) RemoveWindowSubclass(hwnd, frameMessage, id);
        var result = DefSubclassProc(hwnd, message, wParam, lParam);
        if (message == WindowPositionChanged) SyncShape();
        return result;
    }

    private void SyncShape()
    {
        if (!customCorners || syncing || dpi.DpiScaleX == 0 || host is not { IsDisposed: false } source) return;
        syncing = true;
        try
        {
            var hwnd = source.Handle;
            if (!Rounded || IsZoomed(hwnd) || IsIconic(hwnd) || !GetWindowRect(hwnd, out var bounds))
            {
                if (shape.Width != 0 && SetWindowRgn(hwnd, 0, true) != 0) shape = default;
                shadow?.Hide();
                return;
            }

            var width = bounds.Right - bounds.Left;
            var height = bounds.Bottom - bounds.Top;
            if (width <= 0 || height <= 0) return;
            var diameterX = Math.Min(width, Math.Max(1, (int)Math.Round(2 * radius * dpi.DpiScaleX)));
            var diameterY = Math.Min(height, Math.Max(1, (int)Math.Round(2 * radius * dpi.DpiScaleY)));
            var next = (width, height, diameterX, diameterY);
            // WindowChrome can clear the region when changing its glass margin.
            if (shape != next || GetWindowRgnBox(hwnd, out _) != ComplexRegion)
            {
                // GDI's rounded region stops a pixel before its right and bottom bounds.
                var region = CreateRoundRectRgn(0, 0, width + 1, height + 1, diameterX, diameterY);
                if (region == 0 || SetWindowRgn(hwnd, region, true) == 0)
                {
                    if (region != 0) DeleteObject(region);
                    return;
                }
                shape = next; // Windows owns the region after SetWindowRgn succeeds.
            }
            if (!IsWindowVisible(hwnd))
            {
                shadow?.Hide();
                return;
            }

            shadow ??= new Shadow(hwnd, bounds);
            shadow.Place(bounds, diameterX, diameterY, dpi, window.IsActive);
        }
        finally { syncing = false; }
    }

    private sealed class Shadow : IDisposable
    {
        private readonly HwndSource source;
        private readonly DrawingVisual visual = new();
        private (int Width, int Height, int DiameterX, int DiameterY, int Padding, double Scale, bool Active) drawing;

        internal Shadow(nint owner, NativeRect bounds)
        {
            // Ownership keeps the shadow with the browser in the z-order and
            // on its virtual desktop. The hollow surface leaves Glass clear.
            const int transparent = 0x20, toolWindow = 0x80, noActivate = 0x08000000;
            source = new HwndSource(new HwndSourceParameters("Search window shadow")
            {
                ParentWindow = owner,
                WindowStyle = unchecked((int)0x80000000), // WS_POPUP
                ExtendedWindowStyle = transparent | toolWindow | noActivate,
                UsesPerPixelOpacity = true,
                PositionX = bounds.Left, PositionY = bounds.Top, Width = 1, Height = 1
            });
            source.RootVisual = visual;
            source.DpiChanged += (_, _) => SetTransform();
        }

        internal void Place(NativeRect bounds, int diameterX, int diameterY, DpiScale dpi, bool active)
        {
            int width = bounds.Right - bounds.Left, height = bounds.Bottom - bounds.Top;
            var padding = (int)Math.Ceiling(48 * dpi.DpiScaleX);
            var next = (width, height, diameterX, diameterY, padding, dpi.DpiScaleX, active);
            if (drawing != next)
            {
                drawing = next;
                using var dc = visual.RenderOpen();
                var body = new Rect(padding, padding, width, height);
                var rx = diameterX / 2.0;
                var ry = diameterY / 2.0;
                var cutout = body;
                cutout.Inflate(0.5, 0.5);
                var exterior = new CombinedGeometry(GeometryCombineMode.Exclude,
                    new RectangleGeometry(new Rect(0, 0, width + 2 * padding, height + 2 * padding)),
                    new RectangleGeometry(cutout, rx + 0.5, ry + 0.5));
                dc.PushClip(exterior);
                body.Offset(0, 8 * dpi.DpiScaleY);
                var opacity = 0.0;
                for (int step = 18; step > 0; step--)
                {
                    var t = (step - 1) / 18.0;
                    var target = (active ? 0.34 : 0.25) * Math.Pow(1 - t, 3);
                    var ink = new SolidColorBrush(Colors.Black) { Opacity = (target - opacity) / (1 - opacity) };
                    ink.Freeze();
                    var spread = 40 * dpi.DpiScaleX * step / 18.0;
                    var layer = body;
                    layer.Inflate(spread, spread);
                    dc.DrawRoundedRectangle(ink, null, layer, rx + spread, ry + spread);
                    opacity = target;
                }
                dc.Pop();
            }
            SetWindowPos(source.Handle, 0, bounds.Left - padding, bounds.Top - padding,
                width + 2 * padding, height + 2 * padding, KeepZOrder | NoActivate | ShowWindow);
            SetTransform();
        }

        private void SetTransform()
        {
            if (source.CompositionTarget is { } target && visual.Transform?.Value != target.TransformFromDevice)
                visual.Transform = new MatrixTransform(target.TransformFromDevice);
        }

        internal void Hide()
        {
            if (!source.IsDisposed && IsWindowVisible(source.Handle))
                SetWindowPos(source.Handle, 0, 0, 0, 0, 0, NoSize | NoMove | KeepZOrder | NoActivate | HideWindow);
        }

        public void Dispose() => source.Dispose();
    }

    private void SetInk()
    {
        if (SystemParameters.HighContrast)
        {
            outline.BorderBrush = SystemColors.WindowTextBrush;
            return;
        }
        var channel = dark ? (byte)255 : (byte)0;
        var alpha = dark ? window.IsActive ? 60 : 39 : window.IsActive ? 53 : 34;
        var ink = new SolidColorBrush(Color.FromArgb((byte)alpha, channel, channel, channel));
        ink.Freeze();
        outline.BorderBrush = ink;
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr handle, int attribute, ref int value, int length);

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect
    {
        public int Left, Top, Right, Bottom;
    }

    private delegate nint SubclassProc(nint hwnd, uint message, nint wParam, nint lParam, nuint id, nuint data);

    [DllImport("comctl32.dll")] private static extern bool SetWindowSubclass(nint hwnd, SubclassProc callback, nuint id, nuint data);
    [DllImport("comctl32.dll")] private static extern bool RemoveWindowSubclass(nint hwnd, SubclassProc callback, nuint id);
    [DllImport("comctl32.dll")] private static extern nint DefSubclassProc(nint hwnd, uint message, nint wParam, nint lParam);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(nint hwnd, out NativeRect bounds);
    [DllImport("user32.dll")] private static extern bool IsIconic(nint hwnd);
    [DllImport("user32.dll")] private static extern bool IsZoomed(nint hwnd);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(nint hwnd);
    [DllImport("user32.dll")] private static extern int SetWindowRgn(nint hwnd, nint region, bool redraw);
    [DllImport("user32.dll")] private static extern int GetWindowRgnBox(nint hwnd, out NativeRect bounds);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint hwnd, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("gdi32.dll")] private static extern nint CreateRoundRectRgn(int left, int top, int right, int bottom, int width, int height);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(nint handle);
}
