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
        if (step != 0) MoveBySpace((int)step, precise);
        return true;
    }

    private bool CanStepSpaces => Prefs.UsesSpaces && !PrivateWindow && !little &&
        tabScroller is { IsVisible: true } && !closed;

    private Workspace? AdjacentProfileSpace(int step)
    {
        if (!Prefs.ProfilesInOneWindow) return browser.AdjacentSpace(step);
        var spaces = app.OneWindowSpaces(this);
        var current = spaces.ToList().IndexOf(browser.Space);
        if (current < 0 || spaces.Count < 2) return null;
        var next = current + step;
        if (Prefs.WrapSpaces) next = (next % spaces.Count + spaces.Count) % spaces.Count;
        return spaces.ElementAtOrDefault(next);
    }

    private bool MoveBySpace(int step, bool precise = false)
    {
        if (!CanStepSpaces) return false;
        if (AdjacentProfileSpace(step) is { } next)
        {
            if (!app.TryJoinProfileSpace(this, next, precise, step)) ChangeSpace(next, precise);
        }
        else if (tabScroller?.Content is FrameworkElement list && !Prefs.InstantMotion && SystemParameters.ClientAreaAnimation)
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

    // Animate the tab list only. The WebView and caption buttons stay in place.
    private void SlideToSpace(int direction, bool precise)
    {
        if (direction == 0 || Prefs.InstantMotion || !SystemParameters.ClientAreaAnimation ||
            tabScroller?.Content is not FrameworkElement list || barHidden) return;
        var distance = direction * (top ? 120 : LiveColumnWidth);
        var glide = new DoubleAnimationUsingKeyFrames { FillBehavior = FillBehavior.Stop };
        // A wheel packet has no finger velocity. Keep the default release
        // curve for those switches, irrespective of the click/key preference.
        var snappy = Prefs.SnappySpaces && !precise;
        for (var frame = 0; frame < 60; frame++)
        {
            double seconds = frame / 120.0;
            var x = SwipeGlide.offset(seconds, distance, null, snappy);
            var settled = Math.Abs(x) < .1;
            glide.KeyFrames.Add(new LinearDoubleKeyFrame(settled ? 0 : x, KeyTime.FromTimeSpan(TimeSpan.FromSeconds(seconds))));
            if (settled) break;
        }
        var slide = new TranslateTransform();
        list.RenderTransform = slide;
        slide.BeginAnimation(TranslateTransform.XProperty, glide);
    }
}
