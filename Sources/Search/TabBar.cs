using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // Design.swift and TabBar.swift size the title run after the fixed doors,
    // pins, group headings, new tab button and a draggable end have their room.
    private const double StripPillWidth = 186;
    private const double StripPinWidth = 30;
    private const double StripTitleRoom = 36;
    private const double StripMark = 15;
    private const double StripGap = 6;
    private const double StripFixed = 11 + StripMark + StripGap * 3 + 2 + 15 + 7;
    private static readonly DependencyProperty FlexibleTabProperty =
        DependencyProperty.RegisterAttached("FlexibleTab", typeof(bool), typeof(BrowserWindow), new PropertyMetadata(false));

    private static void FitTabBar(ScrollViewer viewport, StackPanel run, FrameworkElement? current)
    {
        var items = run.Children.OfType<FrameworkElement>().ToArray();
        var loose = items.Where(item => (bool)item.GetValue(FlexibleTabProperty)).ToArray();
        viewport.Height = 30;
        viewport.VerticalAlignment = VerticalAlignment.Center;
        viewport.Loaded += (_, _) => Resize();
        viewport.SizeChanged += (_, e) => { if (e.WidthChanged) Resize(); };

        void Resize()
        {
            if (viewport.ActualWidth <= 0) return;
            var spent = Metrics.tabRowHold + Metrics.tabGap;
            foreach (var item in items)
                spent += (bool)item.GetValue(FlexibleTabProperty) ? Metrics.tabGap : item.DesiredSize.Width;
            if (loose.Length != 0)
            {
                var width = Math.Clamp((viewport.ActualWidth - spent) / loose.Length, Metrics.tabMinWidth, StripPillWidth);
                foreach (var item in loose) item.Width = width;
            }
            if (current != null)
                viewport.Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () =>
                {
                    if (current.IsVisible && viewport.IsAncestorOf(current)) current.BringIntoView();
                });
        }
    }

    private static void SizeStripPin(Button button)
    {
        button.Width = StripPinWidth;
        button.Height = 28;
        button.Margin = new Thickness(0, 0, Metrics.tabGap, 0);
        button.Padding = new Thickness(0);
        button.VerticalAlignment = VerticalAlignment.Center;
        button.Tag = new CornerRadius(9);
    }

    private void ConfigureStripTab(Button button, DockPanel row, FrameworkElement mark, Button cross,
        Tab tab, bool active)
    {
        var blank = tab.Url == Address.Blank && !tab.Private;
        var title = row.Children.OfType<PullRequestTitlePanel>().Single();
        var other = row.Children.OfType<FrameworkElement>()
            .Where(item => item != mark && item != title && item != cross).ToArray();
        var canClose = cross.Visibility != Visibility.Collapsed;
        var timer = new DispatcherTimer(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(500) };
        var narrow = false;
        var dwelled = false;
        button.SetValue(FlexibleTabProperty, true);
        button.Height = 28;
        button.Width = StripPillWidth;
        button.VerticalAlignment = VerticalAlignment.Center;
        button.Tag = new CornerRadius(9);
        button.Template = (active ? Design.SidebarSelection : Design.SidebarRow).Value;
        button.Margin = new Thickness(0, 0, Metrics.tabGap, 0);
        button.SizeChanged += (_, args) => { if (args.WidthChanged) Layout(); };
        button.MouseEnter += (_, _) => { if (narrow && active) timer.Start(); Display(); };
        button.MouseLeave += (_, _) => { timer.Stop(); dwelled = false; Display(); };
        button.Unloaded += (_, _) => { timer.Stop(); dwelled = false; };
        cross.IsKeyboardFocusedChanged += (_, _) => Display();
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            dwelled = button.IsMouseOver && narrow && active;
            Display();
        };
        Layout();

        void Layout()
        {
            var room = button.Width - StripFixed + (blank ? StripMark + StripGap : 0);
            if (tab.Popups.Requests.Count != 0) room -= 17 + StripGap;
            narrow = room < StripTitleRoom;
            if (!narrow) { timer.Stop(); dwelled = false; }
            button.Padding = narrow ? new Thickness(0) : new Thickness(11, 0, 7, 0);
            row.LastChildFill = !narrow;
            title.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
            foreach (var sign in other) sign.Visibility = title.Visibility;
            if (active) Design.Use(button, Control.BackgroundProperty, narrow && Design.IsDark(Prefs.Look) ? "PinLive" : "Wash");
            else if (narrow) Design.Use(button, Control.BackgroundProperty, "Tile");
            else button.Background = Brushes.Transparent;
            Display();
        }

        void Display()
        {
            var showCross = canClose && (narrow ? dwelled : button.IsMouseOver || cross.IsKeyboardFocused);
            var beside = Metrics.tabCrossBeside(button.Width);
            var replace = narrow && showCross && !beside;
            mark.Visibility = replace || blank && !narrow ? Visibility.Collapsed : Visibility.Visible;
            mark.Margin = narrow ? new Thickness(Math.Max(0, (button.Width - StripMark) / 2), 0, 0, 0) : new Thickness(0);
            cross.Width = narrow ? 20 : 15;
            cross.Margin = new Thickness(0, 0, replace ? (button.Width - 20) / 2 : 0, 0);
            cross.Visibility = !canClose || narrow && !showCross ? Visibility.Collapsed : Visibility.Visible;
            cross.IsHitTestVisible = showCross;
            cross.Opacity = showCross ? 1 : 0;
        }
    }

    private static Border StripPinLine()
    {
        var line = new Border { Width = 1, Height = 20, VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(0, 0, Metrics.tabGap, 0), SnapsToDevicePixels = true };
        AutomationProperties.SetAutomationId(line, "StripPinLine");
        Design.Use(line, Border.BackgroundProperty, "Hairline");
        return line;
    }
}
