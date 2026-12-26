using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Shell;

namespace Search.Windows;

/// Keep the outer shadow in the desktop compositor. A WPF DropShadowEffect
/// would be clipped at the HWND and rasterize the browser's entire contents.
internal sealed class WindowCorners
{
    private const int RenderingPolicy = 2;
    private const int CornerPreference = 33;
    private const int BorderColor = 34;
    private const int NoSystemBorder = -2; // DWMWA_COLOR_NONE
    private readonly Window window;
    private readonly WindowChrome frame;
    private readonly double radius;
    private readonly Border outline = new() { IsHitTestVisible = false, Focusable = false };
    private bool dark;
    private bool fullScreen;
    internal bool Square { get; private set; }

    internal WindowCorners(Window window, Grid surface, double resize, double radius, bool dark)
    {
        this.window = window;
        this.radius = radius;
        this.dark = dark;
        // A zero glass margin makes WindowChrome cut a custom window region,
        // which also removes the DWM shadow. The content covers this margin.
        frame = new WindowChrome
        {
            CaptionHeight = 0, ResizeBorderThickness = new Thickness(resize),
            GlassFrameThickness = new Thickness(1), UseAeroCaptionButtons = false, CornerRadius = new CornerRadius(radius)
        };
        WindowChrome.SetWindowChrome(window, frame);
        AutomationProperties.SetAutomationId(outline, "WindowOutline");
        Panel.SetZIndex(outline, int.MaxValue);
        surface.Children.Add(outline);
        window.SourceInitialized += (_, _) =>
        {
            SystemParameters.StaticPropertyChanged += OnSystemChanged;
            ApplyFrame();
        };
        window.DpiChanged += (_, e) => SetScale(e.NewDpi);
        window.Activated += (_, _) => SetInk();
        window.Deactivated += (_, _) => SetInk();
        window.StateChanged += (_, _) => ApplyFrame();
        window.Closed += (_, _) => SystemParameters.StaticPropertyChanged -= OnSystemChanged;
    }

    private void OnSystemChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName == nameof(SystemParameters.HighContrast)) SetInk();
    }

    internal void Update(bool square, bool fullScreen, bool dark)
    {
        if (Square == square && this.fullScreen == fullScreen && this.dark == dark) return;
        if (Square != square) frame.CornerRadius = new CornerRadius(square ? 0 : radius);
        Square = square;
        this.fullScreen = fullScreen;
        this.dark = dark;
        ApplyFrame();
    }

    private void ApplyFrame()
    {
        if (PresentationSource.FromVisual(window) is not HwndSource source) return;
        var normal = !fullScreen && window.WindowState == WindowState.Normal;
        outline.Visibility = normal ? Visibility.Visible : Visibility.Collapsed;
        SetScale(VisualTreeHelper.GetDpi(window));
        SetInk();

        // On Windows 11 the compositor clips both the window and its shadow
        // to the chosen corners. Keep just one translucent stroke over the
        // actual space color, even when Windows draws accent-colored borders.
        if (normal) Set(RenderingPolicy, 2); // DWMNCRP_ENABLED
        var rounded = normal && !Square && OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000);
        if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
        {
            Set(CornerPreference, rounded ? 2 : 1);
            Set(BorderColor, NoSystemBorder);
        }
        outline.CornerRadius = new CornerRadius(rounded ? 8 : 0);

        void Set(int attribute, int value) =>
            _ = DwmSetWindowAttribute(source.Handle, attribute, ref value, sizeof(int));
    }

    private void SetScale(DpiScale dpi) =>
        outline.BorderThickness = new Thickness(1 / dpi.DpiScaleX, 1 / dpi.DpiScaleY, 1 / dpi.DpiScaleX, 1 / dpi.DpiScaleY);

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
}
