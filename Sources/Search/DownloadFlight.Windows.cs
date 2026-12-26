using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using Flight = Search.Core.DownloadFlight;
using Path = System.IO.Path;

namespace Search.Windows;

internal sealed partial class App
{
    internal void DownloadBegan(BrowserWindow sender, string profile, string fileName)
    {
        foreach (var window in windows)
            if (window.CurrentProfile == profile && !window.IsClosed)
                window.BeginDownloadMotion(sender == window, fileName);
    }
}

internal sealed partial class TabPage
{
    internal void MakeRoomForDownload()
    {
        if (linkCard == null) return;
        var room = owner.DownloadsEdge ? Flight.EdgeRoom : 0;
        linkCard.Margin = owner.Prefs.SidebarOnRight
            ? new Thickness(10, 10, 10 + room, 10) : new Thickness(10 + room, 10, 10, 10);
    }
}

internal sealed partial class BrowserWindow
{
    private sealed record Trip(Point From, long Began, double Duration, bool Edge, string Profile);

    private (Point Point, long When)? downloadPress;
    private Trip? trip;
    private FrameworkElement? flyingIcon;
    private readonly ScaleTransform flyingScale = new();
    private readonly TranslateTransform flyingOffset = new();
    private int edgeMotion, checkMotion;
    private string? lastCompletedProfile;
    private string? edgeProfile;
    private bool ReducedDownloads => Prefs.InstantMotion || !SystemParameters.ClientAreaAnimation;
    private bool LightDownloads => Prefs.SavePower && SleepResources.Saving;
    internal bool DownloadsEdge { get; private set; }
    internal bool HasDownloadFlight => trip != null;
    internal bool DownloadChecking { get; private set; }

    private void SetupDownloadFlights()
    {
        downloadEdge.Visibility = Visibility.Collapsed;
        downloadEdge.IsHitTestVisible = false;
        downloadEdge.Effect = new DropShadowEffect { BlurRadius = 10, ShadowDepth = 4, Direction = 270, Opacity = .12 };
        AddHandler(Mouse.PreviewMouseDownEvent, new MouseButtonEventHandler((_, args) =>
        {
            if (args.ChangedButton is MouseButton.Left or MouseButton.Right)
                RememberDownloadPress(args.GetPosition(root));
        }), handledEventsToo: true);
        IsVisibleChanged += (_, _) =>
        {
            if (IsVisible) UpdateDownloadDoor();
            else
            {
                CloseDownloadsPopup();
                CancelDownloadMotion();
            }
        };
        StateChanged += (_, _) =>
        {
            if (WindowState != WindowState.Minimized) return;
            CloseDownloadsPopup();
            CancelDownloadMotion();
        };
        page.SizeChanged += (_, _) => SizeDownloadsSidePanel();
        Closed += (_, _) => CancelDownloadMotion();
    }

    internal void RememberDownloadPress(Point point) => downloadPress = (point, Stopwatch.GetTimestamp());

    internal void BeginDownloadMotion(bool fromHere, string fileName)
    {
        var press = fromHere ? downloadPress : null;
        if (fromHere) downloadPress = null;
        if (press == null || !Flight.CanLaunch(Prefs.AnimatesDownloads, ReducedDownloads, WebsitePopup,
            IsVisible && WindowState != WindowState.Minimized, Stopwatch.GetElapsedTime(press.Value.When).TotalSeconds))
        {
            if (trip == null) PulseDownload();
            return;
        }
        EndFlight();
        var folded = RestingFolded && !OverPage;
        if (folded) SetDownloadEdge(true, animate: true);
        flyingIcon = DownloadFileIcon.ForExtension(Path.GetExtension(fileName)) is { } icon
            ? new Image { Source = icon } : Design.Icon("\uE8A5", "Ink", Flight.IconSize);
        flyingIcon.Width = flyingIcon.Height = Flight.IconSize;
        flyingIcon.HorizontalAlignment = HorizontalAlignment.Left;
        flyingIcon.VerticalAlignment = VerticalAlignment.Top;
        flyingIcon.IsHitTestVisible = false;
        flyingIcon.Opacity = 0;
        flyingIcon.Effect = new DropShadowEffect { BlurRadius = 4, ShadowDepth = 2, Direction = 270, Opacity = .18 };
        flyingIcon.RenderTransformOrigin = new Point(.5, .5);
        var transform = new TransformGroup();
        transform.Children.Add(flyingScale);
        transform.Children.Add(flyingOffset);
        flyingIcon.RenderTransform = transform;
        Panel.SetZIndex(flyingIcon, 100);
        root.Children.Add(flyingIcon);
        trip = new Trip(press.Value.Point, Stopwatch.GetTimestamp(), Flight.Duration(LightDownloads), folded, CurrentProfile);
        CompositionTarget.Rendering += FollowDownload;
    }

    private void FollowDownload(object? sender, EventArgs args)
    {
        if (trip is not { } current || flyingIcon == null) return;
        if (closed || !IsVisible || ReducedDownloads || !Prefs.AnimatesDownloads || current.Profile != CurrentProfile)
        {
            CancelDownloadMotion();
            return;
        }
        var t = Math.Clamp(Stopwatch.GetElapsedTime(current.Began).TotalSeconds / current.Duration, 0, 1);
        if (t >= 1)
        {
            EndFlight();
            PulseDownload();
            return;
        }
        // Resolve the target on every frame. Resizing, folding or changing
        // layouts can move the door while the icon is already in the air.
        var target = Flight.EdgeCenter(root.ActualWidth, root.ActualHeight, Prefs.SidebarOnRight);
        if (!current.Edge && downloadDoor is { IsVisible: true, ActualWidth: > 0, ActualHeight: > 0 } door &&
            root.IsAncestorOf(door))
        {
            var topLeft = door.TranslatePoint(default, root);
            var box = new Rect(topLeft, door.RenderSize);
            if (box.IntersectsWith(new Rect(root.RenderSize)))
                target = (box.Left + box.Width / 2, box.Top + box.Height / 2);
        }
        var position = Flight.Point((current.From.X, current.From.Y), target, t);
        flyingScale.ScaleX = flyingScale.ScaleY = Flight.Scale(Flight.Glide(t));
        flyingOffset.X = position.X - Flight.IconSize / 2;
        flyingOffset.Y = position.Y - Flight.IconSize / 2;
        flyingIcon.Opacity = Flight.Opacity(t);
    }

    private void EndFlight()
    {
        if (trip == null) return;
        CompositionTarget.Rendering -= FollowDownload;
        if (flyingIcon != null) root.Children.Remove(flyingIcon);
        trip = null;
        flyingIcon = null;
    }

    private void CancelDownloadMotion()
    {
        EndFlight();
        downloadPress = null;
        checkMotion++;
        DownloadChecking = false;
        downloadDial?.Check(false, false);
        if (downloadDial != null)
        {
            downloadDial.RenderTransform = Transform.Identity;
            if (closed || !IsVisible || WindowState == WindowState.Minimized) downloadDial.Spin(false);
        }
        SetDownloadEdge(false, animate: false);
    }

    private void UpdateDownloadMotion(bool active, bool completed)
    {
        if (!Prefs.AnimatesDownloads || ReducedDownloads || !IsVisible || WindowState == WindowState.Minimized ||
            trip is { } current && current.Profile != CurrentProfile || edgeProfile != null && edgeProfile != CurrentProfile ||
            DownloadChecking && lastCompletedProfile != CurrentProfile)
        {
            if (trip != null || DownloadChecking || DownloadsEdge) CancelDownloadMotion();
        }
        if (DownloadsEdge && (!RestingFolded || !active && !completed))
            SetDownloadEdge(false, animate: false);
        if (!completed)
        {
            lastCompletedProfile = null;
            if (DownloadChecking)
            {
                checkMotion++;
                DownloadChecking = false;
                downloadDial?.Check(false, false);
            }
            return;
        }
        if (lastCompletedProfile == CurrentProfile) return;
        lastCompletedProfile = CurrentProfile;
        if (!Prefs.AnimatesDownloads || ReducedDownloads || !IsVisible || WindowState == WindowState.Minimized) return;
        DownloadChecking = true;
        downloadDial?.Check(true, true);
        _ = FinishCheck(++checkMotion);
    }

    private async Task FinishCheck(int ticket)
    {
        await Task.Delay(TimeSpan.FromSeconds(Flight.Check));
        if (closed || ticket != checkMotion) return;
        DownloadChecking = false;
        downloadDial?.Check(false, !ReducedDownloads);
        SetDownloadEdge(false, animate: !ReducedDownloads);
    }

    private void SetDownloadEdge(bool show, bool animate)
    {
        if (DownloadsEdge == show && (show || downloadEdge.Visibility == Visibility.Collapsed || animate)) return;
        DownloadsEdge = show;
        edgeProfile = show ? CurrentProfile : null;
        var ticket = ++edgeMotion;
        var right = Prefs.SidebarOnRight;
        foreach (var page in web.Values) page.MakeRoomForDownload();
        peek?.MakeRoomForDownload();
        status.Margin = new Thickness(15 + (show && !right ? Flight.EdgeRoom : 0), 5, 15, 13);
        downloadEdge.BeginAnimation(OpacityProperty, null);
        downloadEdge.RenderTransform = Transform.Identity;
        if (!animate)
        {
            downloadEdge.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
            return;
        }
        downloadEdge.Visibility = Visibility.Visible;
        var duration = TimeSpan.FromSeconds(show ? Flight.EdgeIn : Flight.EdgeOut);
        var travel = right ? Flight.EdgeTravel : -Flight.EdgeTravel;
        var move = new TranslateTransform();
        downloadEdge.RenderTransform = move;
        var slide = new DoubleAnimationUsingKeyFrames();
        slide.KeyFrames.Add(new LinearDoubleKeyFrame(show ? travel : 0, TimeSpan.Zero));
        slide.KeyFrames.Add(new SplineDoubleKeyFrame(show ? 0 : travel, duration,
            show ? new KeySpline(0, 0, .58, 1) : new KeySpline(.4, 0, 1, 1)));
        slide.Completed += (_, _) =>
        {
            if (ticket != edgeMotion) return;
            if (!show) downloadEdge.Visibility = Visibility.Collapsed;
            downloadEdge.BeginAnimation(OpacityProperty, null);
            downloadEdge.RenderTransform = Transform.Identity;
        };
        move.BeginAnimation(TranslateTransform.XProperty, slide);
        downloadEdge.BeginAnimation(OpacityProperty, new DoubleAnimation(show ? 0 : 1, show ? 1 : 0, duration));
    }

    private void PlaceDownloadDoor(bool edge)
    {
        if (downloadDoor == null) return;
        downloadEdge.HorizontalAlignment = Prefs.SidebarOnRight ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        downloadEdge.Margin = new Thickness(Flight.EdgeInset);
        downloadDoor.Focusable = !edge;
        downloadDoor.MinHeight = downloadDoor.Width = downloadDoor.Height = edge ? Flight.EdgeSize : 26;
        downloadDoor.Padding = new Thickness(0);
        downloadDoor.Tag = new CornerRadius(edge ? 7 : 8);
        if (edge)
        {
            Design.Use(downloadDoor, BackgroundProperty, "Ground");
            Design.Use(downloadDoor, BorderBrushProperty, "Hairline");
        }
        else
        {
            downloadDoor.Background = Brushes.Transparent;
            downloadDoor.ClearValue(BorderBrushProperty);
        }
    }
}

internal sealed class DownloadDial : Grid
{
    private readonly FrameworkElement rest = Symbols.Draw("arrow.down.circle");
    private readonly FrameworkElement restHover = Symbols.Draw("arrow.down.circle", "Ink");
    private readonly System.Windows.Shapes.Path arrow = new()
    {
        Data = Geometry.Parse("M 6,1.5 L 6,10.5 M 2.5,7 L 6,10.5 L 9.5,7"),
        Width = 12, Height = 12, StrokeThickness = 1.35, StrokeLineJoin = PenLineJoin.Round,
        StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
        Opacity = .75
    };
    private readonly TextBlock tick = Design.Icon("\uE73E", "Ink", 10);
    private readonly Ellipse track = new() { Width = 12, Height = 12, StrokeThickness = 1.5, Opacity = .3 };
    private readonly System.Windows.Shapes.Path arc = new()
    {
        Width = 12, Height = 12, StrokeThickness = 1.5, StrokeStartLineCap = PenLineCap.Round,
        StrokeEndLineCap = PenLineCap.Round, RenderTransformOrigin = new Point(.5, .5), Opacity = .7
    };
    private static readonly DependencyProperty ProgressProperty = DependencyProperty.Register(
        "Progress", typeof(double), typeof(DownloadDial),
        new PropertyMetadata(0d, (target, args) => ((DownloadDial)target).DrawArc((double)args.NewValue)));
    private bool spinning;
    private bool resting;
    private bool hovered;
    private double? drawn;

    internal DownloadDial()
    {
        Width = Height = 12;
        IsHitTestVisible = false;
        Design.Use(arrow, Shape.StrokeProperty, "Ink");
        Design.Use(track, Shape.StrokeProperty, "Muted");
        Design.Use(arc, Shape.StrokeProperty, "Ink");
        tick.Opacity = 0;
        tick.FontWeight = FontWeights.Bold;
        restHover.Opacity = .7;
        Children.Add(rest);
        Children.Add(restHover);
        Children.Add(track);
        Children.Add(arc);
        Children.Add(arrow);
        Children.Add(tick);
    }

    internal void Check(bool shown, bool animated)
    {
        SetGlyphOpacity(tick, shown ? .75 : 0);
        SetGlyphOpacity(arrow, shown ? 0 : .75);

        void SetGlyphOpacity(UIElement glyph, double value)
        {
            var before = glyph.Opacity;
            glyph.BeginAnimation(OpacityProperty, null);
            glyph.Opacity = value;
            if (!animated || before == value) return;
            glyph.BeginAnimation(OpacityProperty, new DoubleAnimation(before, value, TimeSpan.FromSeconds(Flight.CheckFade))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
                FillBehavior = FillBehavior.Stop
            });
        }
    }

    internal void Show(bool active, bool completed, double? progress, bool reduced)
    {
        resting = !active && !completed;
        SetRestingGlyph();
        tick.Visibility = arrow.Visibility = completed && !active ? Visibility.Visible : Visibility.Hidden;
        track.Visibility = active && progress.HasValue ? Visibility.Visible : Visibility.Hidden;
        arc.Visibility = active ? Visibility.Visible : Visibility.Hidden;
        Spin(active && !progress.HasValue && !reduced);
        if (!active)
        {
            BeginAnimation(ProgressProperty, null);
            drawn = null;
            return;
        }
        var fraction = Math.Clamp(progress ?? .28, .02, 1);
        if (reduced) BeginAnimation(ProgressProperty, null);
        if (drawn == fraction) return;
        var prior = (double)GetValue(ProgressProperty);
        BeginAnimation(ProgressProperty, null);
        SetValue(ProgressProperty, fraction);
        if (drawn.HasValue && progress.HasValue && !reduced)
            BeginAnimation(ProgressProperty, new DoubleAnimation(prior, fraction, TimeSpan.FromSeconds(.2))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
                FillBehavior = FillBehavior.Stop
            });
        drawn = fraction;
    }

    internal void Hover(bool over)
    {
        hovered = over;
        SetRestingGlyph();
    }

    private void SetRestingGlyph()
    {
        rest.Visibility = resting && !hovered ? Visibility.Visible : Visibility.Hidden;
        restHover.Visibility = resting && hovered ? Visibility.Visible : Visibility.Hidden;
    }

    internal void Spin(bool spin)
    {
        if (spinning == spin) return;
        spinning = spin;
        if (spin)
        {
            var turn = new RotateTransform();
            arc.RenderTransform = turn;
            turn.BeginAnimation(RotateTransform.AngleProperty, new DoubleAnimation(0, 360, TimeSpan.FromSeconds(.85))
            { RepeatBehavior = RepeatBehavior.Forever });
        }
        else
        {
            if (arc.RenderTransform is RotateTransform turn) turn.BeginAnimation(RotateTransform.AngleProperty, null);
            arc.RenderTransform = Transform.Identity;
        }
    }

    private void DrawArc(double fraction)
    {
        var center = new Point(6, 6);
        const double radius = 5.25;
        if (fraction == 1) arc.Data = new EllipseGeometry(center, radius, radius);
        else
        {
            var angle = fraction * 2 * Math.PI;
            var end = new Point(6 + Math.Sin(angle) * radius, 6 - Math.Cos(angle) * radius);
            var figure = new PathFigure { StartPoint = new Point(6, 6 - radius), IsFilled = false };
            figure.Segments.Add(new ArcSegment(end, new Size(radius, radius), 0, fraction > .5,
                SweepDirection.Clockwise, true));
            arc.Data = new PathGeometry([figure]);
        }
    }
}

internal static class DownloadFileIcon
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct ShellFileInfo
    {
        public IntPtr Icon;
        public int Index;
        public uint Attributes;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)] public string Kind;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern IntPtr SHGetFileInfoW(string path, uint attributes, out ShellFileInfo info, uint size, uint flags);
    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr icon);

    internal static ImageSource? ForExtension(string extension)
    {
        // SHGFI_USEFILEATTRIBUTES asks the shell for the registered type's
        // icon without opening a download or resolving a supplied path.
        if (extension.Length is < 2 or > 20 || !extension.Skip(1).All(char.IsAsciiLetterOrDigit)) extension = ".bin";
        const uint normalFile = 0x80, icon = 0x100, useFileAttributes = 0x10;
        if (SHGetFileInfoW("file" + extension, normalFile, out var file, (uint)Marshal.SizeOf<ShellFileInfo>(),
            icon | useFileAttributes) == IntPtr.Zero || file.Icon == IntPtr.Zero) return null;
        try
        {
            var bitmap = Imaging.CreateBitmapSourceFromHIcon(file.Icon, Int32Rect.Empty,
                BitmapSizeOptions.FromWidthAndHeight(32, 32));
            bitmap.Freeze();
            return bitmap;
        }
        catch (Exception error) when (error is COMException or ArgumentException or InvalidOperationException) { return null; }
        finally { DestroyIcon(file.Icon); }
    }
}
