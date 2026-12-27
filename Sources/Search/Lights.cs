using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Shell;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private TrafficLightButton? maximizeButton;
    private TrafficLightButton? pressedMaximizeButton;
    private TrafficLights? lights;
    private const int CancelMode = 0x001F;
    private const int NcHitTest = 0x0084;
    private const int NcMouseMove = 0x00A0;
    private const int NcLeftButtonDown = 0x00A1;
    private const int NcLeftButtonUp = 0x00A2;
    private const int NcLeftButtonDoubleClick = 0x00A3;
    private const int LeftButtonUp = 0x0202;
    private const int NcMouseLeave = 0x02A2;
    private const int CaptureChanged = 0x0215;
    private const int HitMaximize = 9;

    protected override void OnSourceInitialized(EventArgs args)
    {
        base.OnSourceInitialized(args);
        UpdateFoldCorners();
        if (PresentationSource.FromVisual(this) is HwndSource source)
        {
            source.AddHook(CaptionMessages);
            source.AddHook(SpaceMessages);
        }
        Activated += (_, _) => lights?.Refresh();
        Deactivated += (_, _) => lights?.Refresh();
    }

    private StackPanel MakeWindowControls(bool vertical)
    {
        if (fullScreen && !Prefs.LightsInFullScreen)
        {
            lights = null;
            return new StackPanel();
        }
        var previous = lights;
        var group = new TrafficLights(this, vertical, Design.IsDark(Prefs.Look));
        lights = group;
        group.Add(LightKind.Close, "Close", () => SystemCommands.CloseWindow(this));
        var yellow = group.Add(LightKind.Minimize, "Minimize", () => SystemCommands.MinimizeWindow(this));
        yellow.IsEnabled = !fullScreen;
        var restore = WindowState == WindowState.Maximized;
        maximizeButton = group.Add(fullScreen || restore ? LightKind.Restore : LightKind.Zoom,
            fullScreen ? "Exit full screen" : restore ? "Restore" : "Maximize", ToggleMaximize);
        if (previous != null && previous.Orientation != group.Orientation &&
            !Prefs.InstantMotion && SystemParameters.ClientAreaAnimation && !top && !fullScreen)
            group.Turn(vertical);
        return group;
    }

    private void ToggleMaximize()
    {
        if (fullScreen) { ToggleFullScreen(); return; }
        if (WindowState == WindowState.Maximized) SystemCommands.RestoreWindow(this);
        else SystemCommands.MaximizeWindow(this);
    }

    private IntPtr CaptionMessages(IntPtr window, int message, IntPtr value, IntPtr coordinates, ref bool handled)
    {
        if (message is CancelMode or CaptureChanged) pressedMaximizeButton = null;
        if (pressedMaximizeButton is { } pressed && message is LeftButtonUp or NcLeftButtonUp)
        {
            pressedMaximizeButton = null;
            if (GetCapture() == window) _ = ReleaseCapture();
            handled = true;
            var point = CaptionPoint(coordinates);
            if (message == LeftButtonUp)
            {
                if (!GetClientScreenOrigin(window, out var origin)) return IntPtr.Zero;
                point.Offset(origin.X, origin.Y);
            }
            if (!fullScreen && pressed == maximizeButton && CaptionContains(pressed, point)) ToggleMaximize();
            return IntPtr.Zero;
        }
        if (maximizeButton is not { IsLoaded: true, IsVisible: true, IsEnabled: true } button || fullScreen ||
            !OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
            return IntPtr.Zero;
        if (value == HitMaximize && message is NcLeftButtonDown or NcLeftButtonDoubleClick)
        {
            // Snap needs a native hit result. Track the click ourselves so Windows
            // never tries to press or draw a system caption button for this hit.
            pressedMaximizeButton = button;
            _ = SetCapture(window);
            handled = true;
            return IntPtr.Zero;
        }
        if (message == NcHitTest && CaptionContains(button, CaptionPoint(coordinates)))
        {
            handled = true;
            return new IntPtr(HitMaximize);
        }
        // Windows handles pointer tracking over the green button for Snap Layouts.
        // Forward that hover to the group, just like WPF pointer and focus events.
        if (message is NcMouseMove or NcMouseLeave)
            lights?.SetSnapHover(message == NcMouseMove && value.ToInt64() == HitMaximize);
        return IntPtr.Zero;
    }

    private static bool CaptionContains(TrafficLightButton button, Point screen)
    {
        if (!button.IsLoaded || !button.IsVisible || !button.IsEnabled) return false;
        var point = button.PointFromScreen(screen);
        return new Rect(button.RenderSize).Contains(point);
    }

    private static Point CaptionPoint(nint coordinates) =>
        new((short)coordinates.ToInt64(), (short)(coordinates.ToInt64() >> 16));

    [DllImport("user32.dll")] private static extern nint SetCapture(nint window);
    [DllImport("user32.dll")] private static extern nint GetCapture();
    [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool ReleaseCapture();
}

internal enum LightKind { Close, Minimize, Zoom, Restore }

internal sealed class TrafficLights : StackPanel
{
    internal const double Spacing = 23;
    internal const double Diameter = 14;
    internal const double HitSize = Diameter + 4;
    internal const double Inset = (Spacing - HitSize) / 2;
    private readonly Window owner;
    private bool snapHover;
    private bool pointerInside;
    internal bool Dark { get; }
    internal bool Revealed => snapHover || pointerInside || IsKeyboardFocusWithin;
    internal bool Colored => owner.IsActive || Revealed;

    internal TrafficLights(Window owner, bool vertical, bool dark)
    {
        this.owner = owner;
        Dark = dark;
        Orientation = vertical ? Orientation.Vertical : Orientation.Horizontal;
        HorizontalAlignment = vertical ? HorizontalAlignment.Center : HorizontalAlignment.Left;
        VerticalAlignment = VerticalAlignment.Center;
        Background = Brushes.Transparent;
        MouseEnter += (_, e) => TrackPointer(e.GetPosition(this));
        MouseMove += (_, e) => TrackPointer(e.GetPosition(this));
        MouseLeave += (_, _) => TrackPointer(null);
        IsKeyboardFocusWithinChanged += (_, _) => Refresh();
        IsVisibleChanged += (_, _) => ResetTracking();
        Unloaded += (_, _) => ResetTracking();
    }

    // Search tracks the union of the circles plus two points on each side.
    // This includes the gaps, while the actual click and Snap targets stay separate.
    internal void TrackPointer(Point? position)
    {
        var inside = position is { } p && Children.Count != 0 &&
            p.X >= Inset && p.Y >= Inset && p.X < ActualWidth - Inset && p.Y < ActualHeight - Inset;
        if (pointerInside == inside) return;
        pointerInside = inside;
        Refresh();
    }

    private void ResetTracking()
    {
        TrackPointer(null);
        SetSnapHover(false);
    }

    internal TrafficLightButton Add(LightKind kind, string name, Action run)
    {
        var button = new TrafficLightButton(this, kind) { ToolTip = name };
        button.Click += (_, _) => run();
        WindowChrome.SetIsHitTestVisibleInChrome(button, true);
        AutomationProperties.SetName(button, name);
        Children.Add(button);
        return button;
    }

    internal void SetSnapHover(bool value)
    {
        if (snapHover == value) return;
        snapHover = value;
        Refresh();
    }

    internal void Refresh()
    {
        foreach (TrafficLightButton button in Children) button.InvalidateVisual();
    }

    internal void Turn(bool vertical)
    {
        // Animate the actual hit targets with the column. The red light stays
        // at the pivot, four points higher when the lights stand vertically.
        var sign = vertical ? 1 : -1;
        for (var i = 0; i < Children.Count; i++)
        {
            var transform = new TranslateTransform();
            Children[i].RenderTransform = transform;
            Slide(TranslateTransform.XProperty, sign * i * Spacing);
            Slide(TranslateTransform.YProperty, sign * (4 - i * Spacing));
            void Slide(DependencyProperty property, double from) =>
                transform.BeginAnimation(property, new DoubleAnimation(from, 0, TimeSpan.FromMilliseconds(vertical ? 220 : 260))
                {
                    EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.Stop
                });
        }
    }
}

internal sealed class TrafficLightButton : Button
{
    private static readonly Geometry Outward = Geometry.Parse("M-3.6,2.1 V-3.6 H2.1 Z M3.6,-2.1 V3.6 H-2.1 Z");
    private static readonly Geometry Inward = Geometry.Parse("M-4.5,-0.35 H-0.35 V-4.5 Z M4.5,0.35 H0.35 V4.5 Z");
    // Golden Gate lights have a saturated core, a softer lower reflection and
    // two narrow arcs of light on the rim. Keep these in local coordinates so
    // stacking the lights never rotates the highlight or the button signs.
    private static readonly Brush[] ActiveColors =
    [
        Face(0xF04D43, 0xE94339, 0xF8796A),
        Face(0xFFBF00, 0xF5AC00, 0xFFDB34),
        Face(0x10C500, 0x07B000, 0x5ADC37)
    ];

    private static Brush Face(int core, int edge, int glow)
    {
        static Color Rgb(int n) => Color.FromRgb((byte)(n >> 16), (byte)(n >> 8), (byte)n);
        var brush = new RadialGradientBrush
        {
            Center = new Point(.5, .61), GradientOrigin = new Point(.5, .88),
            RadiusX = .58, RadiusY = .63, GradientStops =
            {
                new GradientStop(Rgb(glow), 0),
                new GradientStop(Rgb(core), .53),
                new GradientStop(Rgb(edge), 1)
            }
        };
        brush.Freeze();
        return brush;
    }

    private static readonly Brush Reflections = new LinearGradientBrush
    {
        StartPoint = new Point(.5, 0), EndPoint = new Point(.5, 1),
        GradientStops =
        {
            new GradientStop(Color.FromArgb(218, 255, 255, 255), 0),
            new GradientStop(Color.FromArgb(45, 255, 255, 255), .085),
            new GradientStop(Color.FromArgb(0, 255, 255, 255), .24),
            new GradientStop(Color.FromArgb(0, 255, 255, 255), .79),
            new GradientStop(Color.FromArgb(37, 255, 255, 255), .89),
            new GradientStop(Color.FromArgb(194, 255, 255, 255), 1)
        }
    };
    private static readonly Brush DimLight = new SolidColorBrush(Color.FromRgb(204, 204, 204));
    private static readonly Brush DimDark = new SolidColorBrush(Color.FromRgb(77, 77, 77));
    private static readonly Brush Glyph = new SolidColorBrush(Color.FromArgb(179, 0, 0, 0));
    private static readonly Pen Rim = new(new SolidColorBrush(Color.FromArgb(42, 0, 0, 0)), .5);
    private static readonly Brush Shade = new SolidColorBrush(Color.FromArgb(50, 0, 0, 0));
    private static readonly Brush Down = new SolidColorBrush(Color.FromArgb(43, 0, 0, 0));
    private static readonly ControlTemplate Empty = new(typeof(Button)) { VisualTree = new FrameworkElementFactory(typeof(Border)) };
    private readonly TrafficLights group;
    internal LightKind Kind { get; }

    internal TrafficLightButton(TrafficLights group, LightKind kind)
    {
        this.group = group;
        Kind = kind;
        Width = Height = TrafficLights.HitSize;
        Margin = new Thickness(TrafficLights.Inset);
        Background = BorderBrush = Brushes.Transparent;
        BorderThickness = Padding = new Thickness(0);
        Template = Empty;
    }

    protected override void OnPropertyChanged(DependencyPropertyChangedEventArgs args)
    {
        base.OnPropertyChanged(args);
        if (args.Property == IsPressedProperty || args.Property == IsEnabledProperty || args.Property == IsKeyboardFocusedProperty)
            InvalidateVisual();
    }

    protected override void OnRender(DrawingContext dc)
    {
        dc.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
        var center = new Point(ActualWidth / 2, ActualHeight / 2);
        var contrast = SystemParameters.HighContrast;
        var colored = group.Colored && IsEnabled;
        var face = contrast ? SystemColors.ControlBrush : colored ? ActiveColors[Math.Min((int)Kind, 2)] :
            group.Dark ? DimDark : DimLight;
        const double radius = TrafficLights.Diameter / 2;
        if (contrast)
            dc.DrawEllipse(face, new Pen(SystemColors.ControlTextBrush, 1), center, radius - .5, radius - .5);
        else if (colored)
        {
            dc.DrawEllipse(Shade, null, new Point(center.X, center.Y + .5), radius + .5, radius + .5);
            dc.DrawEllipse(face, null, center, radius, radius);
            dc.DrawEllipse(Reflections, Rim, center, radius - .25, radius - .25);
        }
        else dc.DrawEllipse(face, null, center, radius, radius);
        if (IsPressed) dc.DrawEllipse(Down, null, center, radius, radius);
        if (!IsEnabled || !contrast && !group.Revealed) return;
        dc.PushTransform(new TranslateTransform(center.X, center.Y));
        var ink = contrast ? SystemColors.ControlTextBrush : Glyph;
        var stroke = new Pen(ink, 1.4) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        switch (Kind)
        {
            case LightKind.Close:
                dc.DrawLine(stroke, new Point(-2.7, -2.7), new Point(2.7, 2.7));
                dc.DrawLine(stroke, new Point(-2.7, 2.7), new Point(2.7, -2.7));
                break;
            case LightKind.Minimize:
                dc.DrawLine(stroke, new Point(-3.5, 0), new Point(3.5, 0));
                break;
            default:
                dc.DrawGeometry(ink, null, Kind == LightKind.Restore ? Inward : Outward);
                break;
        }
        dc.Pop();
    }
}
