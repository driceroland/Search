using System.Diagnostics;
using System.Windows.Threading;

namespace Search.Windows;

/// <summary>Remember each Settings section independently. Search results have no saved position.</summary>
internal sealed class ScrollKept
{
    private readonly ScrollViewer scroll;
    private readonly Func<bool> smooth;
    private readonly Dictionary<string, double> offsets = [];
    private readonly DispatcherTimer settle;
    private readonly DispatcherTimer glide;
    private string? section;
    private double? pending;
    private WheelGlide.Spring? spring;
    private long timestamp;

    internal ScrollKept(ScrollViewer scroll, Func<bool> smooth)
    {
        this.scroll = scroll;
        this.smooth = smooth;
        settle = new DispatcherTimer(DispatcherPriority.Background, scroll.Dispatcher) { Interval = TimeSpan.FromMilliseconds(500) };
        settle.Tick += (_, _) => Settle();
        glide = new DispatcherTimer(DispatcherPriority.Input, scroll.Dispatcher) { Interval = TimeSpan.FromSeconds(1.0 / 120) };
        glide.Tick += (_, _) => Step();
        scroll.Loaded += (_, _) => Restore();
        scroll.Unloaded += (_, _) =>
        {
            settle.Stop();
            StopGlide();
        };
        scroll.ScrollChanged += (_, args) =>
        {
            if (args.OriginalSource != scroll || !scroll.IsLoaded || section == null) return;
            if (pending.HasValue) RestoreAfterLayout();
            else offsets[section] = Math.Max(0, args.VerticalOffset);
        };
        scroll.PreviewMouseDown += (_, _) => Settle();
        scroll.PreviewKeyDown += (_, _) => Settle();
        scroll.PreviewMouseWheel += Wheel;
    }

    internal void Show(string? name)
    {
        if (section == name && name != null) return;
        StopGlide();
        section = name;
        Restore();
    }

    private void Restore()
    {
        settle.Stop();
        pending = section == null ? 0 : offsets.GetValueOrDefault(section);
        if (!scroll.IsLoaded) return;
        _ = scroll.Dispatcher.BeginInvoke(DispatcherPriority.Loaded, RestoreAfterLayout);
        settle.Start();
    }

    private void RestoreAfterLayout()
    {
        if (!scroll.IsLoaded || pending is not { } target) return;
        var reach = scroll.ScrollableHeight;
        scroll.ScrollToVerticalOffset(Math.Min(target, reach));
        if (reach >= target) Settle();
    }

    private void Settle()
    {
        pending = null;
        settle.Stop();
    }

    private void Wheel(object sender, MouseWheelEventArgs args)
    {
        Settle();
        if (args.Handled || args.OriginalSource is not DependencyObject source) return;
        // Nested code editors and lists keep their own wheel.
        for (var item = source; item != scroll && item is Visual; item = VisualTreeHelper.GetParent(item))
            if (item is ScrollViewer) return;
        var modifiers = Keyboard.Modifiers;
        var shift = (modifiers & ModifierKeys.Shift) != 0;
        if ((shift ? scroll.ScrollableWidth : scroll.ScrollableHeight) <= 0 ||
            WheelGlide.Travel(args.Delta, SystemParameters.WheelScrollLines, smooth(), args.StylusDevice != null,
                (modifiers & ~ModifierKeys.Shift) != ModifierKeys.None, shift, !SystemParameters.ClientAreaAnimation) is not { } delta)
        {
            StopGlide();
            return;
        }
        args.Handled = true;
        (spring ??= new()).Add(delta);
        glide.Start();
    }

    private void Step()
    {
        if (spring == null || !scroll.IsLoaded || !smooth())
        {
            StopGlide();
            return;
        }
        var now = Stopwatch.GetTimestamp();
        var step = spring.Step(timestamp == 0 ? 1.0 / 120 : Stopwatch.GetElapsedTime(timestamp, now).TotalSeconds);
        timestamp = now;
        if (step.X != 0) scroll.ScrollToHorizontalOffset(scroll.HorizontalOffset + step.X);
        if (step.Y != 0) scroll.ScrollToVerticalOffset(scroll.VerticalOffset + step.Y);
        if (step.Settled) StopGlide();
    }

    private void StopGlide()
    {
        glide.Stop();
        spring = null;
        timestamp = 0;
    }
}
