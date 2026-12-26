using System.Windows.Media.Animation;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private WheelSteps wheel = new();
    private const int MouseHorizontalWheel = 0x020E;

    private void AttachTabGestures(ScrollViewer scroller, bool horizontal)
    {
        scroller.PreviewMouseDown += (_, args) =>
        {
            if (args.ChangedButton is not (MouseButton.XButton1 or MouseButton.XButton2)) return;
            args.Handled = MoveBySpace(args.ChangedButton == MouseButton.XButton1 ? -1 : 1);
        };
        if (!horizontal) return;
        scroller.PreviewMouseWheel += (_, args) =>
        {
            if (Keyboard.Modifiers != ModifierKeys.None) return;
            args.Handled = ScrollTabs(scroller, 0, args.Delta, args.StylusDevice?.TabletDevice.Type == TabletDeviceType.Stylus);
        };
    }

    private IntPtr SpaceMessages(IntPtr handle, int message, IntPtr value, IntPtr coordinates, ref bool handled)
    {
        if (message != MouseHorizontalWheel || tabScroller is not { IsLoaded: true, IsVisible: true } tabs ||
            Keyboard.Modifiers != ModifierKeys.None) return IntPtr.Zero;
        var packed = coordinates.ToInt64();
        var point = tabs.PointFromScreen(new Point((short)packed, (short)(packed >> 16)));
        if (point.X < 0 || point.Y < 0 || point.X >= tabs.ActualWidth || point.Y >= tabs.ActualHeight) return IntPtr.Zero;
        handled = ScrollTabs(tabs, (short)(value.ToInt64() >> 16), 0, false);
        return IntPtr.Zero;
    }

    internal bool ScrollTabs(ScrollViewer scroller, int dx, int dy, bool pen)
    {
        if (scroller != tabScroller || dx == 0 && dy == 0) return false;
        var sidebar = Prefs.Layout == TabLayout.Sidebar;
        var delta = dx != 0 ? dx : dy;
        var precise = delta % Mouse.MouseWheelDeltaForOneLine != 0;
        var divisor = precise ? 4.0 : Mouse.MouseWheelDeltaForOneLine;
        var x = dx / divisor;
        var y = dy / divisor;
        if (!sidebar && scroller.ScrollableWidth > 0 &&
            (dx != 0 || WheelSteps.sideways(x, y, precise, false, false, false, true, true)))
        {
            var shift = WheelSteps.runShift(dx == 0 ? y : -x, precise);
            scroller.ScrollToHorizontalOffset(WheelSteps.runOrigin(scroller.HorizontalOffset, shift,
                scroller.ExtentWidth, scroller.ViewportWidth));
            return true;
        }

        if (!CanStepSpaces) return false;
        var along = WheelSteps.along(x, y, sidebar, pen);
        if (along == 0) return false;
        var step = wheel.feed(along, !precise, pen, Environment.TickCount64 / 1000.0);
        if (step != 0) MoveBySpace((int)step);
        return true;
    }

    private bool CanStepSpaces => Prefs.UsesSpaces && !PrivateWindow && !little &&
        tabScroller is { IsVisible: true } && !closed;

    private bool MoveBySpace(int step)
    {
        if (!CanStepSpaces) return false;
        if (browser.AdjacentSpace(step) is { } next)
            ChangeSpace(next);
        else if (tabScroller?.Content is FrameworkElement list && SystemParameters.ClientAreaAnimation)
        {
            var travel = SpaceSwipe.blockedGive(-step * Math.Min(list.ActualWidth, 120), Prefs.Layout == TabLayout.Sidebar);
            if (travel == 0) return true;
            var slide = new TranslateTransform();
            list.RenderTransform = slide;
            slide.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(travel, 0, TimeSpan.FromMilliseconds(180))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.Stop
            });
        }
        return true;
    }
}
