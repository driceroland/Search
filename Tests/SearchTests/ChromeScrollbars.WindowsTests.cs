using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseChromeScrollbars(App app, CancellationToken token)
    {
        var savedFade = app.Prefs.ScrollbarsFade;
        var savedMotion = app.Prefs.InstantMotion;
        var viewer = new ScrollViewer
        {
            Content = new Border { Width = 900, Height = 1100 },
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto
        };
        var column = new ScrollViewer
        {
            Style = new Style(typeof(ScrollViewer)),
            Width = 52, Content = new Border { Height = 800 },
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
        };
        ChromeScrollbars.Use(column);
        var items = VirtualizedScrollbarItems();
        var panel = new StackPanel();
        viewer.Height = 120;
        items.Height = 120;
        panel.Children.Add(viewer);
        panel.Children.Add(items);
        var popup = new Popup { PlacementTarget = viewer, StaysOpen = true, Child = column };
        column.Height = 92;
        var host = new Window
        {
            Width = 260, Height = 260, WindowStyle = WindowStyle.None, ShowInTaskbar = false,
            ShowActivated = false, Content = panel, Left = -10000, Top = -10000
        };
        try
        {
            await SetFade(false);
            host.Show();
            popup.IsOpen = true;
            await Settle();
            var vertical = Rail(viewer, "PART_VerticalScrollBar");
            var horizontal = Rail(viewer, "PART_HorizontalScrollBar");
            Check(vertical.IsVisible && horizontal.IsVisible, "Both native scrollbar parts follow the viewer's axis policies.");
            Check(FrameworkElementAutomationPeer.CreatePeerForElement(viewer)?.GetPattern(PatternInterface.Scroll)
                is IScrollProvider { HorizontallyScrollable: true, VerticallyScrollable: true },
                "The viewer exposes both scroll axes through WPF automation.");
            if (SystemParameters.HighContrast) return;

            var columnRail = Rail(column, "PART_VerticalScrollBar");
            foreach (var rail in new[] { vertical, horizontal, columnRail })
            {
                var thumb = ScrollbarThumb(rail);
                Check(thumb.Template.FindName("Pill", thumb) is Border { Background: SolidColorBrush paint } pill &&
                    paint.Color.A > 0 && pill.BorderThickness == new Thickness(0),
                    "The scrollbar thumb is filled without an outline, including in popups.");
            }
            Check(vertical.ActualWidth == Scrollbars.Thickness && horizontal.ActualHeight == Scrollbars.Thickness &&
                vertical.Opacity == 1 && horizontal.Opacity == 1 && viewer.ViewportWidth == viewer.ActualWidth &&
                viewer.ViewportHeight == viewer.ActualHeight, "The idle Search rails overlay both axes without using viewport space.");
            Check(ScrollbarThumb(vertical).ActualHeight >= Scrollbars.MinimumThumb &&
                ScrollbarThumb(horizontal).ActualWidth >= Scrollbars.MinimumThumb,
                "Both thumb targets retain a usable length on a large scroll extent.");
            Check(columnRail.ActualWidth == Scrollbars.Thickness && column.ViewportWidth == 52 &&
                Rail(column, "PART_HorizontalScrollBar").Visibility == Visibility.Collapsed,
                "An explicitly styled narrow popup keeps its full viewport and disabled horizontal axis.");
            Check(items.Template.FindName("Scroll", items) is ScrollViewer { CanContentScroll: true } list &&
                Rail(list, "PART_VerticalScrollBar").ActualWidth == Scrollbars.Thickness &&
                VisualChildren(list).OfType<VirtualizingStackPanel>().Any(panel => panel.Children.Count is > 0 and < 500),
                "The history-shaped items template keeps its virtualizing panel and uses the Search rail.");

            DragScrollbar(vertical, 0, 32);
            DragScrollbar(horizontal, 35, 0);
            await Settle();
            Check(viewer.VerticalOffset > 0 && viewer.HorizontalOffset > 0, "Dragging either WPF thumb moves its own scroll axis.");
            var offset = viewer.VerticalOffset;
            viewer.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(viewer), 0, Key.PageDown)
            {
                RoutedEvent = Keyboard.KeyDownEvent
            });
            await Settle();
            Check(viewer.VerticalOffset > offset, "Page Down still scrolls the WPF viewer.");
            offset = viewer.VerticalOffset;

            app.Prefs.InstantMotion = true;
            await SetFade(true);
            Check(vertical.Opacity == 0 && !vertical.IsHitTestVisible && horizontal.Opacity == 0 &&
                viewer.VerticalScrollBarVisibility == ScrollBarVisibility.Auto &&
                viewer.HorizontalScrollBarVisibility == ScrollBarVisibility.Auto,
                "The fade preference hides idle rails while preserving the original axis policies.");
            viewer.ScrollToVerticalOffset(offset + 12);
            await Settle();
            Check(viewer.VerticalOffset == offset + 12 && vertical.Opacity == 1 && vertical.IsHitTestVisible && horizontal.Opacity == 0,
                "Scrolling reveals the rail on the axis that moved.");
            for (var attempt = 0; attempt < 80 && vertical.Opacity != 0; attempt++) await Task.Delay(35, token);
            Check(vertical.Opacity == 0 && !vertical.IsHitTestVisible && !vertical.HasAnimatedProperties,
                "Reduced motion removes the rail directly after the idle delay.");

            await SetFade(false);
            Check(ReferenceEquals(vertical, Rail(viewer, "PART_VerticalScrollBar")) &&
                vertical.Opacity == 1 && horizontal.Opacity == 1 && viewer.VerticalOffset == offset + 12,
                "Disabling fade keeps the Search template, full viewport and scroll offset.");
        }
        finally
        {
            popup.IsOpen = false;
            host.Close();
            app.Prefs.InstantMotion = savedMotion;
            await SetFade(savedFade);
        }

        Task Settle() => host.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle, token).Task;

        async Task SetFade(bool fade)
        {
            app.Prefs.ScrollbarsFade = fade;
            await app.ApplyScrollbarPreference().WaitAsync(token);
            await Settle();
        }
    }

    private static ScrollBar Rail(ScrollViewer viewer, string name) =>
        (ScrollBar)viewer.Template.FindName(name, viewer);

    private static Thumb ScrollbarThumb(ScrollBar bar) => ((Track)bar.Template.FindName("PART_Track", bar)).Thumb;

    private static void DragScrollbar(ScrollBar bar, double horizontalChange, double verticalChange)
    {
        var thumb = ScrollbarThumb(bar);
        thumb.RaiseEvent(new DragStartedEventArgs(0, 0) { RoutedEvent = Thumb.DragStartedEvent });
        thumb.RaiseEvent(new DragDeltaEventArgs(horizontalChange, verticalChange) { RoutedEvent = Thumb.DragDeltaEvent });
        thumb.RaiseEvent(new DragCompletedEventArgs(horizontalChange, verticalChange, false)
        {
            RoutedEvent = Thumb.DragCompletedEvent
        });
    }

    private static ItemsControl VirtualizedScrollbarItems()
    {
        var scroll = new FrameworkElementFactory(typeof(ScrollViewer), "Scroll");
        scroll.SetValue(ScrollViewer.CanContentScrollProperty, true);
        scroll.SetValue(ScrollViewer.VerticalScrollBarVisibilityProperty, ScrollBarVisibility.Auto);
        scroll.AppendChild(new FrameworkElementFactory(typeof(ItemsPresenter)));
        var items = new ItemsControl
        {
            Template = new ControlTemplate(typeof(ItemsControl)) { VisualTree = scroll },
            ItemsPanel = new ItemsPanelTemplate(new FrameworkElementFactory(typeof(VirtualizingStackPanel))),
            ItemsSource = Enumerable.Range(0, 500)
        };
        VirtualizingPanel.SetIsVirtualizing(items, true);
        VirtualizingPanel.SetVirtualizationMode(items, VirtualizationMode.Recycling);
        VirtualizingPanel.SetScrollUnit(items, ScrollUnit.Pixel);
        return items;
    }
}
