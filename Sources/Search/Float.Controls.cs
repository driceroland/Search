using System.Diagnostics;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed class FloatingVideo : Window
{
    private readonly BrowserWindow browser;
    private readonly App app;
    private readonly TabPage.Movie movie;
    private readonly Grid layer = new() { Background = Brushes.Black, ClipToBounds = true };
    private readonly Grid chrome = new() { Name = "FloatingVideoChrome", Opacity = 0, IsHitTestVisible = false };
    private readonly Border cover = new() { Background = Brushes.Black, IsHitTestVisible = false };
    private readonly Border drag = new() { Background = Brushes.Transparent };
    private readonly StackPanel transport = new()
    {
        Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center,
        VerticalAlignment = VerticalAlignment.Center
    };
    private readonly VideoProgress progress = new();
    private readonly Button play, skip, tuck;
    private readonly DispatcherTimer opening = new() { Interval = TimeSpan.FromMilliseconds(800) };
    private readonly DispatcherTimer wheelEnd = new() { Interval = TimeSpan.FromMilliseconds(200) };

    private FloatFrame? beforeTuck, beforeDock, pressedFrame, landing, pulledFrom;
    private FloatEdge? resizing;
    private Point grabbed, touchAnchor;
    private Vector wheelTravel;
    private bool dockedRight, pulledRight, closed, released, near, twoFingers, pinching, touchFlicked;
    private double pinchScale = 1, wheelScale = 1;
    private HwndSource? host;
    private EventHandler? moveFrame;
    private long wheelFlickAt = -400;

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
        _ = new WindowCorners(this, layer, movie.Meeting ? 7 : 0, 14, dark: true);
        Design.Apply(this, Look.Dark);
        if (!SystemParameters.HighContrast)
        {
            Resources["Ink"] = Brushes.White;
            Resources["Hover"] = Paint(190, 26);
        }
        MinimumSize();
        Content = layer;
        var screen = Forms.Screen.FromHandle(new WindowInteropHelper(browser).Handle);
        var area = Area(screen, browser);
        var initial = movie.Meeting ? new FloatFrame(0, 0, 420, 330) : new FloatFrame(0, 0, 440, 247);
        var spot = initial.Corner(area, 1, 1, 24);
        if (!movie.Meeting && !movie.Page.Tab.Private && app.Prefs.FloatFrame is { } saved)
        {
            foreach (var monitor in Forms.Screen.AllScreens)
            {
                var bounds = Area(monitor, browser);
                if (saved.Fits(bounds)) { spot = saved.Kept(bounds); break; }
            }
        }
        SetFrame(spot);

        // Meet's live page still receives input below its title area.
        layer.Children.Add(cover);
        layer.Children.Add(drag);
        if (movie.Meeting)
        {
            drag.Height = 45;
            drag.VerticalAlignment = VerticalAlignment.Top;
            drag.MouseLeftButtonDown += (_, e) =>
            {
                if (e.LeftButton != MouseButtonState.Pressed || app.IsTest) return;
                try { DragMove(); }
                catch (InvalidOperationException) { return; }
                if (!released) SetFrame(Frame.Kept(WorkArea));
            };
        }
        else AttachGestures();

        var close = Command(Symbols.Draw("xmark", "Ink", 11), "Close floating video", 30, 30, () => browser.LandVideo());
        PlaceTop(close, 14);
        tuck = Command(Symbols.Draw("minus", "Ink", 11), "Minimize the floating video", 30, 30, ToggleTuck);
        PlaceTop(tuck, 52);
        var back = Command(Glyph(12, "M3 9 L9 3 M4.3 3 H9 V7.7"), "Back to tab", 30, 30,
            () => browser.LandVideo(visit: true));
        PlaceTop(back, 14, right: true);

        var rewind = Command(SeekGlyph(false), "Back 15 seconds", 38, 38, () => _ = browser.RefreshMovie("back"));
        var forward = Command(SeekGlyph(true), "Forward 15 seconds", 38, 38, () => _ = browser.RefreshMovie("forward"));
        play = Command(PlayGlyph(true), "Pause", 50, 50, TogglePlayback);
        play.Margin = new Thickness(16, 0, 16, 0);
        transport.Children.Add(rewind);
        transport.Children.Add(play);
        transport.Children.Add(forward);
        skip = Command(new TextBlock
        {
            Text = "Skip Ad", FontSize = 12, FontWeight = FontWeights.Medium,
            Foreground = SystemParameters.HighContrast ? SystemColors.ControlTextBrush : Brushes.White
        }, "Skip Ad", 78, 28, () => _ = browser.RefreshMovie("skip"));
        skip.Margin = new Thickness(14);
        skip.HorizontalAlignment = HorizontalAlignment.Right;
        skip.VerticalAlignment = VerticalAlignment.Bottom;
        if (!movie.Meeting)
        {
            chrome.Children.Insert(0, MakeScrim());
            chrome.Children.Add(transport);
            chrome.Children.Add(skip);
            chrome.Children.Add(progress);
        }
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
                if (e.Key == Key.Space)
                {
                    if (!e.IsRepeat) TogglePlayback();
                }
                else _ = browser.RefreshMovie(e.Key == Key.Left ? "back" : "forward");
            }
        };
        SourceInitialized += (_, _) =>
        {
            host = (HwndSource)PresentationSource.FromVisual(this);
            if (!movie.Meeting) host.AddHook(WheelMessage);
        };
        opening.Tick += (_, _) => Uncover();
        wheelEnd.Tick += (_, _) => FinishWheel();
        Closed += (_, _) =>
        {
            closed = true;
            if (!released) browser.LandVideo();
        };
        UpdateControls(movie);
    }

    private void PlaceTop(Button button, double inset, bool right = false)
    {
        button.HorizontalAlignment = right ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        button.VerticalAlignment = VerticalAlignment.Top;
        button.Margin = right ? new Thickness(0, 14, inset, 0) : new Thickness(inset, 14, 0, 0);
        chrome.Children.Add(button);
    }

    private static Button Command(FrameworkElement icon, string title, double width, double height, Action run)
    {
        icon.IsHitTestVisible = false;
        var button = Design.Button(icon, title, run);
        button.Background = SystemParameters.HighContrast ? SystemColors.ControlBrush : Paint(140, 26);
        button.Padding = new Thickness(0);
        button.Width = width;
        button.Height = height;
        button.VerticalAlignment = VerticalAlignment.Center;
        button.Tag = new CornerRadius(height / 2);
        return button;
    }

    private static SolidColorBrush Paint(byte alpha, byte gray)
    {
        var brush = new SolidColorBrush(Color.FromArgb(alpha, gray, gray, gray));
        brush.Freeze();
        return brush;
    }

    private static Border MakeScrim()
    {
        var brush = new LinearGradientBrush
        {
            StartPoint = new Point(.5, 0), EndPoint = new Point(.5, 1),
            GradientStops =
            [
                new(Color.FromArgb(115, 0, 0, 0), 0), new(Color.FromArgb(0, 0, 0, 0), .28),
                new(Color.FromArgb(0, 0, 0, 0), .66), new(Color.FromArgb(128, 0, 0, 0), 1)
            ]
        };
        brush.Freeze();
        return new Border { Name = "FloatingVideoScrim", Background = brush, IsHitTestVisible = false };
    }

    private static FrameworkElement PlayGlyph(bool playing) => playing
        ? Glyph(17, """
            M3.3 1 H6 Q6.5 1 6.5 1.5 V15.5 Q6.5 16 6 16 H3.3 Q2.8 16 2.8 15.5 V1.5 Q2.8 1 3.3 1 Z
            M11 1 H13.7 Q14.2 1 14.2 1.5 V15.5 Q14.2 16 13.7 16 H11 Q10.5 16 10.5 15.5 V1.5 Q10.5 1 11 1 Z
            """, fill: true)
        : Glyph(17, "M4 1.6 Q3 1.1 3 2.3 V14.7 Q3 15.9 4 15.4 L15 9.2 Q16 8.5 15 7.8 Z", fill: true);

    private static FrameworkElement SeekGlyph(bool forward) => Glyph(15, forward
        ? "M12.7 4.65 A6.35 6.35 0 1 0 13.1 10.6 M12.7 1.5 V4.65 H9.55"
        : "M2.3 4.65 A6.35 6.35 0 1 1 1.9 10.6 M2.3 1.5 V4.65 H5.45", number: true);

    private static Image Glyph(int size, string path, bool fill = false, bool number = false)
    {
        var ink = SystemParameters.HighContrast ? SystemColors.ControlTextBrush : Brushes.White;
        var line = new Pen(ink, 1.35) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round, LineJoin = PenLineJoin.Round };
        var drawing = new DrawingGroup();
        using (var context = drawing.Open())
        {
            context.DrawRectangle(Brushes.Transparent, null, new Rect(0, 0, size, size));
            context.DrawGeometry(fill ? ink : null, fill ? null : line, Geometry.Parse(path));
            if (number)
            {
                var label = new FormattedText("15", System.Globalization.CultureInfo.InvariantCulture,
                    FlowDirection.LeftToRight, new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal,
                        FontWeights.SemiBold, FontStretches.Normal), 7, ink, 1);
                context.DrawText(label, new Point((size - label.Width) / 2, 4.4));
            }
        }
        drawing.Freeze();
        return new Image { Width = size, Height = size, Source = new DrawingImage(drawing), IsHitTestVisible = false };
    }

    private sealed class VideoProgress : FrameworkElement
    {
        private static readonly Brush Track = Paint(56, 255);
        private static readonly Brush Played = Paint(217, 255);
        private double fraction;

        internal VideoProgress()
        {
            Name = "FloatingVideoProgress";
            Height = 3;
            VerticalAlignment = VerticalAlignment.Bottom;
            IsHitTestVisible = false;
        }

        internal void Show(double value)
        {
            fraction = double.IsFinite(value) ? Math.Clamp(value, 0, 1) : 0;
            InvalidateVisual();
        }

        protected override void OnRender(DrawingContext drawing)
        {
            drawing.DrawRectangle(Track, null, new Rect(RenderSize));
            drawing.DrawRectangle(Played, null, new Rect(0, 0, ActualWidth * fraction, ActualHeight));
        }
    }

    private bool Animates => !app.Prefs.InstantMotion && SystemParameters.ClientAreaAnimation;

    private void Fade(UIElement view, double to, double seconds)
    {
        var from = view.Opacity;
        view.BeginAnimation(OpacityProperty, null);
        view.Opacity = to;
        if (Animates && from != to)
            view.BeginAnimation(OpacityProperty, new DoubleAnimation(from, to, TimeSpan.FromSeconds(seconds))
            {
                FillBehavior = FillBehavior.Stop
            });
    }

    private void Reveal()
    {
        var visible = beforeDock == null && (IsMouseOver || IsKeyboardFocusWithin);
        if (visible == near) return;
        near = visible;
        chrome.IsHitTestVisible = visible;
        Fade(chrome, visible ? 1 : 0, .16);
        if (visible && !released) _ = browser.RefreshMovie();
    }

    private void Uncover()
    {
        opening.Stop();
        if (cover.Opacity > 0) Fade(cover, 0, .12);
    }

    private static FloatFrame Area(Forms.Screen screen, Window window, bool entireScreen = false)
    {
        var dpi = VisualTreeHelper.GetDpi(window);
        var area = entireScreen ? screen.Bounds : screen.WorkingArea;
        return new(area.Left / dpi.DpiScaleX, area.Top / dpi.DpiScaleY,
            area.Width / dpi.DpiScaleX, area.Height / dpi.DpiScaleY);
    }

    private FloatFrame Frame => new(Left, Top, Width, Height);
    private FloatFrame WorkArea => Area(Forms.Screen.FromHandle(new WindowInteropHelper(this).Handle), this);

    private FloatFrame Room(Forms.Screen screen)
    {
        var area = Area(screen, this);
        return new FloatFrame(area.X + 6, area.Y + 6, area.Width - 12, area.Height - 12);
    }

    private void SetFrame(FloatFrame frame)
    {
        Width = frame.Width;
        Height = frame.Height;
        Left = app.IsTest ? -30000 : frame.X;
        Top = app.IsTest ? -30000 : frame.Y;
    }

    private void Remember()
    {
        if (movie.Meeting || movie.Page.Tab.Private || app.IsTest || !IsLoaded) return;
        var spot = beforeTuck ?? beforeDock ?? landing ?? Frame;
        if (!Forms.Screen.AllScreens.Any(screen => spot.Fits(Area(screen, this)))) return;
        if (app.Prefs.FloatFrame == spot) return;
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
        if (beforeTuck == null && (!app.Prefs.FloatMinimizes || beforeDock != null) || movie.Meeting) return;
        var from = landing ?? Frame;
        var restore = beforeTuck;
        if (restore == null && from.Width <= 230) return;
        beforeTuck = restore == null ? from : null;
        if (restore == null) MinimumSize();
        var spot = restore ?? from.Tuck(WorkArea);
        var title = beforeTuck == null ? "Minimize the floating video" : "Restore the floating video";
        tuck.Content = Symbols.Draw(beforeTuck == null ? "minus" : "plus", "Ink", 11);
        AutomationProperties.SetName(tuck, title);
        tuck.ToolTip = title;
        UpdateCompactControls();
        MoveTo(spot, .18, compact: true);
    }

    private void UpdateCompactControls()
    {
        tuck.Visibility = !movie.Meeting && app.Prefs.FloatMinimizes ? Visibility.Visible : Visibility.Collapsed;
        transport.Visibility = progress.Visibility = beforeTuck == null ? Visibility.Visible : Visibility.Collapsed;
        skip.Visibility = movie.SkipAd && beforeTuck == null ? Visibility.Visible : Visibility.Collapsed;
    }

    private void AttachGestures()
    {
        PreviewMouseWheel += (_, e) =>
        {
            var keys = Keyboard.Modifiers;
            e.Handled = Scroll(e.Delta, keys.HasFlag(ModifierKeys.Shift), keys.HasFlag(ModifierKeys.Control), e.GetPosition(layer));
        };
        drag.MouseLeftButtonDown += (_, e) =>
        {
            if (app.IsTest) return;
            wheelEnd.Stop();
            wheelScale = 1;
            wheelTravel = new Vector();
            if (pulledFrom is { } home) { pulledFrom = null; SetFrame(home); }
            if (beforeDock != null) RestoreDock();
            else if (e.ClickCount == 2 && HandleAt(e.GetPosition(layer)) == null) ToggleTuck();
            else
            {
                StopMove();
                grabbed = layer.PointToScreen(e.GetPosition(layer));
                pressedFrame = Frame;
                resizing = HandleAt(e.GetPosition(layer));
                drag.CaptureMouse();
            }
            e.Handled = true;
        };
        drag.MouseMove += (_, e) =>
        {
            if (app.IsTest) return;
            var at = e.GetPosition(layer);
            drag.Cursor = CursorFor(pressedFrame == null ? HandleAt(at) : resizing);
            if (pressedFrame is not { } was) return;
            var now = layer.PointToScreen(at);
            var dpi = VisualTreeHelper.GetDpi(this);
            var by = new Vector((now.X - grabbed.X) / dpi.DpiScaleX, (now.Y - grabbed.Y) / dpi.DpiScaleY);
            if (resizing is { } edge) SetFrame(was.Resize(edge, by.X, by.Y, WidthLimit));
            else
            {
                var moved = was with { X = was.X + by.X, Y = was.Y + by.Y };
                var screen = Forms.Screen.FromPoint(new System.Drawing.Point((int)now.X, (int)now.Y));
                var area = Room(screen);
                var kept = moved.Kept(area);
                var crossing = moved != kept && moved.Crosses(kept, Area(screen, this, entireScreen: true), Screens());
                SetFrame(crossing ? moved : moved.Stretched(area));
            }
        };
        drag.MouseLeftButtonUp += (_, _) => drag.ReleaseMouseCapture();
        drag.LostMouseCapture += (_, _) =>
        {
            if (pressedFrame == null) return;
            pressedFrame = null;
            var moved = resizing == null;
            resizing = null;
            if (moved && !released)
                MoveTo(Frame.Kept(Room(Forms.Screen.FromPoint(Forms.Cursor.Position))), .9, bounce: true);
            else Remember();
        };
        drag.IsManipulationEnabled = !app.IsTest;
        drag.ManipulationStarting += (_, e) =>
        {
            e.Mode = ManipulationModes.Translate | ManipulationModes.Scale;
            e.ManipulationContainer = layer;
            twoFingers = pinching = touchFlicked = false;
            pinchScale = 1;
        };
        drag.ManipulationDelta += (_, e) =>
        {
            if (!twoFingers && e.Manipulators.Count() >= 2)
            {
                twoFingers = true;
                touchAnchor = new Point(Left + e.ManipulationOrigin.X, Top + e.ManipulationOrigin.Y);
            }
            if (!twoFingers || e.IsInertial) return;
            var scale = e.CumulativeManipulation.Scale;
            var factor = Math.Sqrt(scale.X * scale.Y);
            if (!touchFlicked && beforeTuck == null && beforeDock == null && Math.Abs(factor / pinchScale - 1) > .02)
            {
                if (pulledFrom is { } home) { pulledFrom = null; SetFrame(home); }
                pinching = true;
                ScaleAt(factor / pinchScale, touchAnchor);
                pinchScale = factor;
            }
            if (pinching || touchFlicked) return;
            if (app.Prefs.FloatFlicks)
            {
                var travel = e.CumulativeManipulation.Translation;
                if (!PullSide(travel) && (travel.Length > 120 || CanRestoreDock(travel, 24)))
                {
                    touchFlicked = true;
                    Flick(travel, precise: true);
                }
            }
            else if (beforeDock != null) RestoreDock();
            else
            {
                StopMove();
                var step = e.DeltaManipulation.Translation;
                SetFrame((Frame with { X = Left + step.X, Y = Top + step.Y }).Kept(WorkArea));
            }
        };
        drag.ManipulationCompleted += (_, e) =>
        {
            if (twoFingers && !pinching && !touchFlicked && app.Prefs.FloatFlicks)
                Flick(e.TotalManipulation.Translation, precise: true);
            Remember();
        };
    }

    private FloatEdge? HandleAt(Point point) => beforeTuck == null && beforeDock == null
        ? Frame.PointerHandle(point.X, point.Y) : null;

    private static Cursor CursorFor(FloatEdge? edge) => edge switch
    {
        FloatEdge.TopLeft or FloatEdge.BottomRight => Cursors.SizeNWSE,
        FloatEdge.TopRight or FloatEdge.BottomLeft => Cursors.SizeNESW,
        FloatEdge.Left or FloatEdge.Right => Cursors.SizeWE,
        FloatEdge.Top or FloatEdge.Bottom => Cursors.SizeNS,
        _ => Cursors.Arrow
    };

    private double WidthLimit => Math.Min(WorkArea.Width * .85, WorkArea.Height * Width / Height);
    private IEnumerable<FloatFrame> Screens() => Forms.Screen.AllScreens.Select(screen => Area(screen, this, entireScreen: true));

    private void ScaleAt(double factor, Point anchor)
    {
        if (!double.IsFinite(factor) || factor <= 0 || beforeTuck != null || beforeDock != null) return;
        StopMove();
        SetFrame(Frame.Magnify(factor, anchor.X, anchor.Y, WidthLimit));
        Remember();
    }

    private IntPtr WheelMessage(IntPtr hwnd, int message, IntPtr value, IntPtr boxedPoint, ref bool handled)
    {
        const int horizontalWheel = 0x020E;
        if (message != horizontalWheel) return IntPtr.Zero;
        var coords = boxedPoint.ToInt64();
        var at = layer.PointFromScreen(new Point((short)coords, (short)(coords >> 16)));
        handled = Scroll((short)(value.ToInt64() >> 16), horizontal: true, zoom: false, at);
        return IntPtr.Zero;
    }

    private bool Scroll(int delta, bool horizontal, bool zoom, Point at)
    {
        if (app.IsTest || released || pressedFrame != null || delta == 0 || !new Rect(layer.RenderSize).Contains(at)) return false;
        if (zoom)
        {
            var anchor = new Point(Left + at.X, Top + at.Y);
            if (pulledFrom is { } home) { pulledFrom = null; SetFrame(home); }
            wheelTravel = new Vector();
            wheelScale *= Math.Pow(1.12, delta / 120.0);
            if (Math.Abs(wheelScale - 1) > .02)
            {
                ScaleAt(wheelScale, anchor);
                wheelScale = 1;
            }
            wheelEnd.Stop();
            wheelEnd.Start();
            return true;
        }
        var step = horizontal ? new Vector(delta, 0) : new Vector(0, -delta);
        if (!app.Prefs.FloatFlicks)
        {
            if (beforeDock != null) RestoreDock();
            else
            {
                StopMove();
                var spot = (Frame with { X = Left + step.X / 4, Y = Top + step.Y / 4 }).Kept(WorkArea);
                var dpi = VisualTreeHelper.GetDpi(this);
                var mouse = Forms.Cursor.Position;
                Forms.Cursor.Position = new System.Drawing.Point(mouse.X + (int)Math.Round((spot.X - Left) * dpi.DpiScaleX),
                    mouse.Y + (int)Math.Round((spot.Y - Top) * dpi.DpiScaleY));
                SetFrame(spot);
                Remember();
            }
        }
        else if (delta % 120 != 0 || wheelEnd.IsEnabled)
        {
            wheelTravel += step / 4;
            PullSide(wheelTravel);
            wheelEnd.Stop();
            wheelEnd.Start();
        }
        else if (Environment.TickCount64 - wheelFlickAt >= 400)
        {
            wheelFlickAt = Environment.TickCount64;
            Flick(step, precise: false);
        }
        return true;
    }

    private void FinishWheel()
    {
        wheelEnd.Stop();
        var travel = wheelTravel;
        wheelTravel = new Vector();
        wheelScale = 1;
        if (app.Prefs.FloatFlicks) Flick(travel, precise: true);
        else if (pulledFrom is { } home)
        {
            pulledFrom = null;
            MoveTo(home, .9, bounce: true);
        }
    }

    private bool CanRestoreDock(Vector by, double minimum) => beforeDock != null &&
        Math.Abs(by.X) > Math.Abs(by.Y) && Math.Abs(by.X) > minimum && dockedRight != (by.X > 0);

    private bool? EdgeToward(Vector by, FloatFrame from)
    {
        if (Math.Abs(by.X) <= Math.Abs(by.Y) * 1.2) return null;
        var area = WorkArea;
        var right = by.X > 0;
        var atSide = right ? from.X + from.Width >= area.X + area.Width - 16 : from.X <= area.X + 16;
        var screen = Area(Forms.Screen.FromHandle(new WindowInteropHelper(this).Handle), this, entireScreen: true);
        return atSide && from.CanDock(screen, right, Screens()) ? right : null;
    }

    private bool PullSide(Vector by)
    {
        var from = landing ?? Frame;
        if (beforeDock == null && pulledFrom == null && Math.Abs(by.X) > 6 && EdgeToward(by, from) is { } right)
        {
            StopMove();
            pulledFrom = from;
            pulledRight = right;
        }
        if (pulledFrom is not { } home) return false;
        SetFrame(home with { X = home.X + by.X * .35 });
        return true;
    }

    private void Flick(Vector by, bool precise)
    {
        if (beforeDock != null)
        {
            if (CanRestoreDock(by, 0)) RestoreDock();
            return;
        }
        var from = landing ?? Frame;
        if (pulledFrom is { } home)
        {
            pulledFrom = null;
            if (Math.Abs(by.X) >= 90 && EdgeToward(by, home) == pulledRight) Dock(home, pulledRight);
            else MoveTo(home, .9, bounce: true);
        }
        else if (!precise && EdgeToward(by, from) is { } right) Dock(from, right);
        else if (!precise || by.Length > 20) MoveTo(from.Corner(WorkArea, by.X, by.Y), .6);
    }

    private void Dock(FloatFrame from, bool right)
    {
        beforeDock = from;
        dockedRight = right;
        Reveal();
        MoveTo(from.Docked(WorkArea, right), .6);
    }

    private void RestoreDock()
    {
        if (beforeDock is not { } home) return;
        beforeDock = null;
        Reveal();
        MoveTo(home, .9, bounce: true);
    }

    private void StopMove()
    {
        if (moveFrame != null) CompositionTarget.Rendering -= moveFrame;
        moveFrame = null;
        if (landing is { Width: >= 260 } && beforeTuck == null) MinimumSize();
        landing = null;
    }

    private void MoveTo(FloatFrame target, double seconds, bool bounce = false, bool compact = false)
    {
        StopMove();
        var from = Frame;
        if (!Animates || app.IsTest || from == target)
        {
            SetFrame(target);
            MinimumSize();
            Remember();
            return;
        }
        if (compact) { MinWidth = 220; MinHeight = 90; }
        landing = target;
        var start = Stopwatch.GetTimestamp();
        moveFrame = (_, _) =>
        {
            var t = Stopwatch.GetElapsedTime(start).TotalSeconds;
            if (t >= seconds)
            {
                SetFrame(target);
                StopMove();
                MinimumSize();
                Remember();
                return;
            }
            double p;
            if (compact) { p = t / seconds; p = p * p * (3 - 2 * p); }
            else if (bounce)
            {
                const double omega = 16, zeta = .5;
                var root = Math.Sqrt(1 - zeta * zeta);
                var damped = omega * root * t;
                p = 1 - Math.Exp(-zeta * omega * t) * (Math.Cos(damped) + zeta / root * Math.Sin(damped));
            }
            else p = 1 - (1 + 15 * t) * Math.Exp(-15 * t);
            SetFrame(new FloatFrame(from.X + (target.X - from.X) * p, from.Y + (target.Y - from.Y) * p,
                from.Width + (target.Width - from.Width) * p, from.Height + (target.Height - from.Height) * p));
        };
        CompositionTarget.Rendering += moveFrame;
    }

    private void TogglePlayback()
    {
        SetPlaying(Equals(play.ToolTip, "Play"));
        _ = browser.RefreshMovie("playPause");
    }

    private void SetPlaying(bool playing)
    {
        var title = playing ? "Pause" : "Play";
        if (Equals(play.ToolTip, title)) return;
        play.ToolTip = title;
        AutomationProperties.SetName(play, title);
        play.Content = PlayGlyph(playing);
    }

    internal void UpdateControls(TabPage.Movie current)
    {
        if (current.HasPicture) Uncover();
        if (beforeTuck != null && !app.Prefs.FloatMinimizes)
        {
            if (beforeDock != null) RestoreDock();
            ToggleTuck();
        }
        SetPlaying(current.Playing);
        UpdateCompactControls();
        progress.Show(current.Progress);
        Reveal();
    }

    internal void Open()
    {
        Show();
        movie.Page.PresentMovie(layer, movie.Meeting, () => browser.LandVideo());
        opening.Start();
    }

    internal void ReleaseMovie()
    {
        if (released) return;
        released = true;
        Remember();
        opening.Stop();
        wheelEnd.Stop();
        StopMove();
        if (host is { IsDisposed: false } && !movie.Meeting) host.RemoveHook(WheelMessage);
        movie.Page.ReturnMovie(layer);
        if (!closed) Close();
    }
}
