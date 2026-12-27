using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;
using FoldGesture = Search.Core.Fold;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private readonly Border edgeColumn = new();
    private readonly DispatcherTimer edgeTimer = new(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(25) };
    private bool dockedOverride;
    private Point? edgeCandidate;
    private long edgeSince;
    private bool edgeAsked;
    private bool crossedEdge;
    private bool pointerWasInside;
    private long? leaveAt;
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
    // A column that rests hidden on hover leaves the page's full card in place.
    private bool PageIsCard => Prefs.DrawPageCard(top, little || barHidden && !Prefs.HideSidebarUntilHover, fullScreen);
    private bool WatchEdge => WantsEdgeColumn && !hiddenRevealed && WatchFoldEdge;
    internal bool IsFloatingColumn => edgeColumn.Parent == scene && !foldingAway;
    internal bool HasSquareCorners => windowCorners.Square;

    private void SetupEdgeColumn()
    {
        AutomationProperties.SetAutomationId(edgeColumn, "FoldedColumn");
        edgeTimer.Tick += PollFoldPointer;
        IsVisibleChanged += (_, _) => RefreshEdgeTracking();
        Closed += (_, _) => edgeTimer.Stop();
    }

    private void RefreshEdgeTracking()
    {
        if (!closed && IsVisible && WindowState != WindowState.Minimized && (WatchEdge || OverPage))
        {
            // The test profile supplies pointer samples directly. A chrome
            // refresh while awaiting a page hit test must not discard them.
            if (!app.IsTest) edgeTimer.Start();
        }
        else
        {
            edgeTimer.Stop();
            ResetFoldPointer();
        }
    }

    private void ResetFoldPointer()
    {
        edgeCandidate = null;
        edgeAsked = crossedEdge = pointerWasInside = false;
        leaveAt = null;
    }

    private void LeaveColumn(int delay) => leaveAt = Environment.TickCount64 + delay;

    private async void PollFoldPointer(object? sender, EventArgs args)
    {
        var handle = new WindowInteropHelper(this).Handle;
        if (handle == 0 || !GetFoldCursor(out var cursor)) return;
        var hit = FoldWindowRoot(FoldWindowAtPoint(cursor), 2); // GA_ROOT includes native child content.
        var point = PointFromScreen(new Point(cursor.X, cursor.Y));
        var bounds = new Rect(0, 0, ActualWidth, ActualHeight);
        var monitor = System.Windows.Forms.Screen.FromHandle(handle);
        if (WindowState == WindowState.Maximized)
        {
            // A maximized HWND extends its resize frame beyond the visible monitor.
            var area = fullScreen ? monitor.Bounds : monitor.WorkingArea;
            bounds.Intersect(new Rect(PointFromScreen(new Point(area.Left, area.Top)),
                PointFromScreen(new Point(area.Right, area.Bottom))));
        }
        if (bounds.IsEmpty) return;
        var distance = top ? point.Y - bounds.Top :
            Prefs.SidebarOnRight ? bounds.Right - point.X : point.X - bounds.Left;
        var along = top ? point.X >= bounds.Left && point.X < bounds.Right :
            point.Y >= bounds.Top && point.Y < bounds.Bottom;
        var width = IconsAtEdge ? Metrics.iconColumn : FoldGesture.Edge;
        if (!top && Prefs.HideSidebarUntilHover && along && distance is >= 0 and < FoldGesture.HiddenEdge)
            width = EdgeWidth(bounds, monitor, cursor.Y);
        var beside = hit != handle && IsActive && distance is < 0 and > -FoldGesture.Overshoot &&
            System.Windows.Forms.Screen.FromPoint(new System.Drawing.Point(cursor.X, cursor.Y)).WorkingArea.Contains(cursor.X, cursor.Y);
        await UpdateFoldPointer(point, along ? distance : double.PositiveInfinity, width, hit == handle, beside,
            FoldButtonDown(), Environment.TickCount64, FoldButtonDown);
    }

    internal async Task UpdateFoldPointer(Point point, double distance, double width, bool onWindow,
        bool beside, bool pressed, long now, Func<bool>? stillPressed = null)
    {
        if (closed) return;
        if (OverPage)
        {
            var reach = top ? edgeColumn.ActualHeight : edgeColumn.Width + edgeColumn.Margin.Left + edgeColumn.Margin.Right;
            if (onWindow && distance >= 0 && distance < reach || edgeColumn.IsMouseCaptureWithin ||
                HasFloatingDownloads || nameEditor?.IsKeyboardFocusWithin == true ||
                overlay.Visibility == Visibility.Visible || folderPopup != null)
                leaveAt = null;
            else if (now >= (leaveAt ??= now + FoldGesture.GraceMilliseconds))
                ShowEdgeColumn(false, pointerFold: true);
            return;
        }

        crossedEdge = !pressed && !top && !IconsAtEdge && beside && distance is < 0 and > -FoldGesture.Overshoot &&
            (pointerWasInside || crossedEdge);
        pointerWasInside = !pressed && onWindow && distance >= 0 && double.IsFinite(distance);
        if (!WatchEdge || pressed || !(pointerWasInside && distance < width || crossedEdge))
        {
            edgeCandidate = null;
            return;
        }

        var dwell = top || Prefs.HideSidebarUntilHover || IconsAtEdge;
        // Staying in the band keeps the dwell running, even if the pointer moves along the edge.
        if (edgeCandidate is not { } previous || edgeAsked && (point - previous).Length > 3)
        {
            edgeCandidate = point;
            edgeSince = now;
            edgeAsked = false;
        }
        if (dwell && now - edgeSince < FoldGesture.DwellMilliseconds) return;

        if (!top && Prefs.HideSidebarUntilHover && distance >= FoldGesture.TrueEdge)
        {
            if (edgeAsked) return;
            edgeAsked = true;
            edgeCandidate = point;
            var since = edgeSince;
            var target = await PageHasEdgeTarget(point);
            if (closed || !WatchEdge || edgeCandidate != point || edgeSince != since) return;
            if (target == null || stillPressed?.Invoke() == true)
            {
                // A busy renderer or a click during the async hit test should
                // not disable this edge until the cursor leaves the window.
                edgeCandidate = null;
                return;
            }
            if (FoldGesture.EdgeComes(distance, target) != true) return;
        }
        ShowEdgeColumn(true, pointerFold: true);
        leaveAt = now + 450; // Give the pointer time to follow the entering column.
    }

    private double EdgeWidth(Rect bounds, System.Windows.Forms.Screen screen, int y)
    {
        static FoldGesture.Display Bounds(System.Windows.Forms.Screen monitor)
        {
            var rect = monitor.Bounds;
            return new(rect.Left, rect.Top, rect.Right, rect.Bottom);
        }
        var first = PointToScreen(bounds.TopLeft);
        var last = PointToScreen(bounds.BottomRight);
        var window = new FoldGesture.Display(first.X, first.Y, last.X, last.Y);
        return FoldGesture.HiddenZone(window, Bounds(screen), System.Windows.Forms.Screen.AllScreens.Select(Bounds),
            Prefs.SidebarOnRight, y);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct FoldScreenPoint { public int X, Y; }

    [DllImport("user32.dll", EntryPoint = "GetCursorPos")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetFoldCursor(out FoldScreenPoint point);

    [DllImport("user32.dll", EntryPoint = "WindowFromPoint")]
    private static extern nint FoldWindowAtPoint(FoldScreenPoint point);

    [DllImport("user32.dll", EntryPoint = "GetAncestor")]
    private static extern nint FoldWindowRoot(nint window, uint flags);

    [DllImport("user32.dll", EntryPoint = "GetAsyncKeyState")]
    private static extern short FoldKeyState(int key);

    private static bool FoldButtonDown() => FoldKeyState(1) < 0 || FoldKeyState(2) < 0 ||
        FoldKeyState(4) < 0 || FoldKeyState(5) < 0 || FoldKeyState(6) < 0;

    internal async Task<bool?> PageHasEdgeTarget(Point point)
    {
        // Ask the pane under the pointer. If the renderer is busy, leave
        // the wider band to the page and keep only the true edge active.
        foreach (var target in web.Values.Concat(peek == null ? [] : new[] { peek }).Reverse())
        {
            var view = target.View;
            if (!view.IsVisible || view.ActualHeight <= 0 || view.ActualWidth <= 0 ||
                Window.GetWindow(view) != this) continue;
            var local = TranslatePoint(point, view);
            if (local.X < 0 || local.Y < 0 || local.X >= view.ActualWidth || local.Y >= view.ActualHeight) continue;
            var script = FormattableString.Invariant($$"""
                (() => {
                    const x = {{local.X / view.ActualWidth}} * innerWidth, y = {{local.Y / view.ActualHeight}} * innerHeight;
                    let node = document.elementFromPoint(x, y);
                    for (let depth = 0; depth < 32 && node?.shadowRoot; depth++) {
                        const next = node.shadowRoot.elementFromPoint(x, y);
                        if (!next || next === node) break;
                        node = next;
                    }
                    return !!node && (!!node.closest('a,button,input,textarea,select,iframe,video,[contenteditable],[role=button],[role=link],[tabindex],[onclick]') ||
                        ['pointer','grab','text','ew-resize','col-resize'].includes(getComputedStyle(node).cursor));
                })()
                """);
            try
            {
                var result = await target.Execute(script).WaitAsync(TimeSpan.FromSeconds(FoldGesture.AskWait));
                return result switch { "true" => true, "false" => false, _ => null };
            }
            catch (TimeoutException) { return null; }
        }
        return false;
    }

    internal void ShowEdgeColumn(bool open, bool pointerFold = false)
    {
        if (closed || open == hiddenRevealed || open && !WatchEdge) return;
        hiddenRevealed = open;
        ResetFoldPointer();
        DrawChrome(pointerFold);
    }

    // The WPF overlay sits above the composition surface. The page keeps its
    // exact bounds while the pointer visits the folded column or top strip.
    private void PresentFold(bool wasVisible, bool pointerFold)
    {
        var visible = !top && !little && !WebsitePopup && (!barHidden || OverPage);
        var changed = wasColumnVisible.HasValue && wasVisible != visible;
        wasColumnVisible = visible;
        var fades = !SystemParameters.ClientAreaAnimation;
        var duration = FoldGesture.Duration(visible, Prefs.SlidesColumn, Prefs.InstantMotion, fades);
        var oldElement = foldingAway || edgeColumn.RenderTransform is TranslateTransform ||
            edgeColumn.HasAnimatedProperties ? (FrameworkElement)edgeColumn : sidebar;
        var wasMoving = fades ? oldElement.HasAnimatedProperties : oldElement.RenderTransform is TranslateTransform;
        var before = fades ? oldElement.Opacity : (oldElement.RenderTransform as TranslateTransform)?.X ?? 0;
        if (duration == TimeSpan.Zero && !Prefs.InstantMotion && !fades && (pointerFold || wasMoving))
            duration = TimeSpan.FromMilliseconds(visible ? 180 : 145);
        var animate = !top && !little && !WebsitePopup && !fullScreen && duration != TimeSpan.Zero;
        if (!animate || visible && !OverPage && foldingAway)
        {
            motionTicket++;
            foldingAway = false;
            sidebar.BeginAnimation(OpacityProperty, null);
            sidebar.RenderTransform = Transform.Identity;
            edgeColumn.BeginAnimation(OpacityProperty, null);
            edgeColumn.RenderTransform = Transform.Identity;
        }
        if (animate && changed)
        {
            motionTicket++;
            foldingAway = !visible && barHidden;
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
        if (!changed || !animate) return;
        FrameworkElement element = OverPage || foldingAway ? edgeColumn : sidebar;
        var ticket = motionTicket;
        var travel = (Prefs.SidebarOnRight ? 1 : -1) * (Prefs.SidebarWidth + Design.CardGap * 2);
        var start = fades ? 0 : travel;
        var end = fades ? 1 : 0;
        var movement = new DoubleAnimation(wasMoving && element == oldElement ? before : visible ? start : end,
            visible ? end : start, duration)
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
        var square = Prefs.SquareFolded && Prefs.Layout == TabLayout.Sidebar && RestingFolded && !fullScreen;
        windowCorners.Update(square, fullScreen);
    }
}
