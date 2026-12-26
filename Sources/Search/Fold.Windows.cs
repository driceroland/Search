using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shell;
using FoldGesture = Search.Core.Fold;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private readonly Border edgeColumn = new();
    private bool dockedOverride;
    private bool? squareCornerApplied;
    private int edgeTicket;
    private int motionTicket;
    private bool? wasColumnVisible;
    private bool foldingAway;
    private bool IconsAtEdge => !top && Prefs.Sidebar == SidebarState.Icons && Prefs.FoldToIcons &&
        !Prefs.HideSidebarUntilHover;
    private bool RestingFolded => !little && !WebsitePopup && !dockedOverride &&
        (Prefs.Sidebar == SidebarState.Hidden || !top && Prefs.HideSidebarUntilHover);
    private bool WantsEdgeColumn => (RestingFolded || IconsAtEdge) && !little && !WebsitePopup;
    private bool OpeningIcons => IconsAtEdge && hiddenRevealed;
    private bool OverPage => WantsEdgeColumn && hiddenRevealed;
    private bool WatchEdge => WantsEdgeColumn && !hiddenRevealed && WatchFoldEdge;
    internal bool IsFloatingColumn => edgeColumn.Parent == scene && !foldingAway;
    internal bool HasSquareCorners => squareCornerApplied == true;

    private void SetupEdgeColumn()
    {
        AutomationProperties.SetAutomationId(edgeColumn, "FoldedColumn");
        edgeColumn.MouseLeave += (_, _) => LeaveColumn(FoldGesture.GraceMilliseconds);
        edgeColumn.MouseEnter += (_, _) => edgeTicket++;
        edgeColumn.LostKeyboardFocus += (_, _) =>
        {
            if (!edgeColumn.IsMouseOver) LeaveColumn(FoldGesture.GraceMilliseconds);
        };
        Deactivated += (_, _) =>
        {
            if (!edgeColumn.IsMouseOver) LeaveColumn(FoldGesture.GraceMilliseconds);
        };
    }

    private async void LeaveColumn(int delay)
    {
        if (!OverPage) return;
        var ticket = ++edgeTicket;
        await Task.Delay(delay);
        if (closed || ticket != edgeTicket || !OverPage || edgeColumn.IsMouseOver ||
            edgeColumn.IsMouseCaptureWithin || nameEditor?.IsKeyboardFocusWithin == true ||
            overlay.Visibility == Visibility.Visible || folderPopup != null) return;
        ShowEdgeColumn(false);
    }

    private async void ReachEdge(bool flung)
    {
        if (!WatchEdge || Mouse.LeftButton == MouseButtonState.Pressed) return;
        var ticket = ++edgeTicket;
        if (Prefs.HideSidebarUntilHover || top || flung)
        {
            await Task.Delay(FoldGesture.DwellMilliseconds);
            if (closed || !IsActive || ticket != edgeTicket || !WatchEdge || Mouse.LeftButton == MouseButtonState.Pressed) return;
            var point = Mouse.GetPosition(this);
            var distance = top ? point.Y : Prefs.SidebarOnRight ? ActualWidth - point.X : point.X;
            if (distance >= FoldGesture.Edge || distance < -FoldGesture.Overshoot && Prefs.HideSidebarUntilHover) return;
        }
        ShowEdgeColumn(true);
        if (flung) LeaveColumn(450);
    }

    internal void ShowEdgeColumn(bool open)
    {
        if (closed || open == hiddenRevealed || open && !WatchEdge) return;
        edgeTicket++;
        hiddenRevealed = open;
        lastFoldPoint = null;
        DrawChrome();
    }

    // The WPF overlay sits above the composition surface. The page keeps its
    // exact bounds while the pointer visits the folded column or top strip.
    private void PresentFold(bool wasVisible)
    {
        var visible = !top && !little && !WebsitePopup && (!barHidden || OverPage);
        var changed = wasColumnVisible.HasValue && wasVisible != visible;
        wasColumnVisible = visible;
        var fades = !SystemParameters.ClientAreaAnimation;
        var duration = FoldGesture.Duration(visible, Prefs.SlidesColumn, Prefs.InstantMotion, fades);
        if (top || little || WebsitePopup || fullScreen || duration == TimeSpan.Zero)
        {
            motionTicket++;
            foldingAway = false;
            sidebar.BeginAnimation(OpacityProperty, null);
            sidebar.RenderTransform = Transform.Identity;
            edgeColumn.BeginAnimation(OpacityProperty, null);
            edgeColumn.RenderTransform = Transform.Identity;
        }
        else if (changed)
        {
            motionTicket++;
            foldingAway = !visible;
        }
        if (OverPage || foldingAway)
        {
            var card = FoldGesture.Floats(true, fullScreen, Prefs.PageCard, !top, Prefs.FloatingColumn);
            var gap = card ? Design.CardGap : 0;
            edgeColumn.Margin = new Thickness(gap);
            edgeColumn.CornerRadius = new CornerRadius(card ? Design.CardRadius : 0);
            edgeColumn.BorderThickness = new Thickness(card ? 1 : 0);
            edgeColumn.Effect = card ? new DropShadowEffect { BlurRadius = 16, ShadowDepth = 3, Opacity = .16 } : null;
            edgeColumn.HorizontalAlignment = top ? HorizontalAlignment.Stretch :
                Prefs.SidebarOnRight ? HorizontalAlignment.Right : HorizontalAlignment.Left;
            edgeColumn.VerticalAlignment = top ? VerticalAlignment.Top : VerticalAlignment.Stretch;
            edgeColumn.Width = top ? double.NaN : Math.Clamp(Prefs.SidebarWidth, Metrics.sideMin, Metrics.sideMax);
            edgeColumn.IsHitTestVisible = !foldingAway;
            Design.Use(edgeColumn, Border.BackgroundProperty, Prefs.PageCard ? "Frame" : "Ground");
            Design.Use(edgeColumn, Border.BorderBrushProperty, "Hairline");
            if (top) edgeColumn.Child = MakeTopStrip();
            else
            {
                MakeSidebar();
                edgeColumn.Child = sidebar;
            }
            Grid.SetColumnSpan(edgeColumn, Math.Max(1, scene.ColumnDefinitions.Count));
            Panel.SetZIndex(edgeColumn, 3);
            scene.Children.Add(edgeColumn);
        }
        if (!changed || duration == TimeSpan.Zero || top || fullScreen || little || WebsitePopup) return;
        FrameworkElement element = OverPage || foldingAway ? edgeColumn : sidebar;
        var ticket = motionTicket;
        var travel = (Prefs.SidebarOnRight ? 1 : -1) * (Prefs.SidebarWidth + Design.CardGap * 2);
        var start = fades ? 0 : travel;
        var end = fades ? 1 : 0;
        var movement = new DoubleAnimation(visible ? start : end, visible ? end : start, duration)
        {
            EasingFunction = new QuadraticEase { EasingMode = visible ? EasingMode.EaseOut : EasingMode.EaseIn },
            FillBehavior = FillBehavior.HoldEnd
        };
        movement.Completed += (_, _) =>
        {
            if (closed || ticket != motionTicket) return;
            if (foldingAway)
            {
                foldingAway = false;
                edgeColumn.Child = null;
                scene.Children.Remove(edgeColumn);
            }
            element.RenderTransform = Transform.Identity;
            element.BeginAnimation(OpacityProperty, null);
        };
        element.BeginAnimation(OpacityProperty, null);
        element.RenderTransform = Transform.Identity;
        if (fades) element.BeginAnimation(OpacityProperty, movement);
        else
        {
            var slide = new TranslateTransform();
            element.RenderTransform = slide;
            slide.BeginAnimation(TranslateTransform.XProperty, movement);
        }
    }

    private void UpdateFoldCorners()
    {
        if (PresentationSource.FromVisual(this) is not HwndSource source) return;
        var square = Prefs.SquareFolded && Prefs.Layout == TabLayout.Sidebar && RestingFolded && !fullScreen;
        if (squareCornerApplied == square) return;
        squareCornerApplied = square;
        if (WindowChrome.GetWindowChrome(this) is { } frame)
            frame.CornerRadius = new CornerRadius(square ? 0 : 10);
        if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
        {
            var preference = square ? 1 : 0;
            _ = DwmSetWindowAttribute(source.Handle, 33, ref preference, sizeof(int));
        }
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr handle, int attribute, ref int value, int length);
}
