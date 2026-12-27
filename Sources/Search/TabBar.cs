using System.Windows.Automation;
using System.Windows.Data;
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
    private static readonly TimeSpan StripCloseDelay = TimeSpan.FromMilliseconds(500);
    private static readonly DependencyProperty FlexibleTabProperty =
        DependencyProperty.RegisterAttached("FlexibleTab", typeof(bool), typeof(BrowserWindow), new PropertyMetadata(false));
    private static readonly DependencyProperty StripAfterProperty =
        DependencyProperty.RegisterAttached("StripAfter", typeof(object), typeof(BrowserWindow), new PropertyMetadata(null));
    private static readonly DependencyProperty StripLiveFillProperty =
        DependencyProperty.RegisterAttached("StripLiveFill", typeof(string), typeof(BrowserWindow), new PropertyMetadata("Wash"));
    private static readonly Lazy<ControlTemplate> StripViewportTemplate = new(MakeStripViewportTemplate);

    private ScrollViewer? fittedStrip;
    private Guid? fittedStripSpace;
    private Guid? fittedStripTab;
    private Border? stripSelection;
    private Guid? stripCloseSpace;
    private double? stripCloseWidth;
    private long stripCloseUntil;

    private static ControlTemplate MakeStripViewportTemplate()
    {
        var root = new FrameworkElementFactory(typeof(DockPanel));
        root.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
        // The scroll content and its tail are siblings. Scrolling a crowded
        // run can never take the new-tab button or the drag area with it.
        var content = new FrameworkElementFactory(typeof(ScrollContentPresenter), "PART_ScrollContentPresenter");
        content.SetValue(DockPanel.DockProperty, Dock.Left);
        content.SetValue(FrameworkElement.WidthProperty, 0d);
        content.SetValue(ScrollContentPresenter.ContentProperty, new TemplateBindingExtension(ContentControl.ContentProperty));
        content.SetValue(ScrollContentPresenter.CanContentScrollProperty, new TemplateBindingExtension(ScrollViewer.CanContentScrollProperty));
        root.AppendChild(content);
        var after = new FrameworkElementFactory(typeof(ContentPresenter));
        after.SetBinding(ContentPresenter.ContentProperty, new Binding { Path = new PropertyPath(StripAfterProperty), RelativeSource = RelativeSource.TemplatedParent });
        root.AppendChild(after);
        return new ControlTemplate(typeof(ScrollViewer)) { VisualTree = root };
    }

    private void FitTabBar(ScrollViewer viewport, StackPanel run, FrameworkElement? current)
    {
        var outer = (DockPanel)viewport.Content;
        var grab = outer.Children[1];
        outer.Children.Clear();
        var items = run.Children.OfType<FrameworkElement>().ToList();
        var plus = items.OfType<Button>().FirstOrDefault(button => AutomationProperties.GetName(button) == "New tab (Ctrl+T)");
        if (plus != null)
        {
            run.Children.Remove(plus);
            items.Remove(plus);
            plus.Margin = new Thickness(Metrics.tabGap, 0, 0, 0);
            DockPanel.SetDock(plus, Dock.Left);
        }
        var tail = new DockPanel();
        if (plus != null) tail.Children.Add(plus);
        tail.Children.Add(grab);
        viewport.Template = StripViewportTemplate.Value;
        viewport.SetValue(StripAfterProperty, tail);
        viewport.Height = 30;
        viewport.VerticalAlignment = VerticalAlignment.Center;
        var space = browser.Space.Id;
        var active = Active?.Id;
        var sameSpace = fittedStrip != null && fittedStripSpace == space && ReferenceEquals(tabScroller, fittedStrip);
        var overflow = sameSpace && fittedStrip!.ScrollableWidth > .5;
        var previousWidth = sameSpace ? stripSelection!.Width : 0;
        var previousX = sameSpace ? ((TranslateTransform)stripSelection!.RenderTransform).X : 0;
        var changed = fittedStripTab != active;
        var selection = new Border
        {
            Height = 28, Width = 0, CornerRadius = new CornerRadius(9), HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false, RenderTransform = new TranslateTransform()
        };
        AutomationProperties.SetAutomationId(selection, "StripActivePill");
        var body = new Grid();
        var plate = new Canvas { IsHitTestVisible = false };
        Canvas.SetTop(selection, 1);
        plate.Children.Add(selection);
        body.Children.Add(plate);
        body.Children.Add(run);
        viewport.Content = body;
        fittedStrip = viewport;
        fittedStripSpace = space;
        fittedStripTab = active;
        stripSelection = selection;

        if (Active?.SharedPinUrl is { } shared && shortcutRows.TryGetValue(shared, out var sharedPin))
            current = sharedPin;
        else if (active is Guid id && shortcutRows.TryGetValue(id, out var activeRow))
            current = activeRow;
        if (current != null && !run.IsAncestorOf(current)) current = null;
        var live = current as Button;
        if (live != null && !items.Contains(live)) live = null; // Split panes draw their own selection.
        var picked = browser.Selection.Select(id => shortcutRows.GetValueOrDefault(id)).ToHashSet();
        foreach (var pin in items.OfType<Button>().Where(button => button.Width == StripPinWidth))
        {
            var selected = picked.Contains(pin);
            pin.Template = Design.SidebarSelection.Value;
            if (selected) StripSelectionEdge(pin);
            Design.Use(pin, Control.BackgroundProperty, selected ? "Wash" : "Tile");
            void Hover() => Design.Use(pin, Control.BackgroundProperty, selected || pin.IsMouseOver ? "Wash" : "Tile");
            if (pin == live)
            {
                pin.Background = Brushes.Transparent;
                pin.SetValue(StripLiveFillProperty, "PinLive");
            }
            else
            {
                pin.MouseEnter += (_, _) => Hover();
                pin.MouseLeave += (_, _) => Hover();
            }
        }

        var loose = items.OfType<Button>().Where(item => (bool)item.GetValue(FlexibleTabProperty)).ToArray();
        var fixedItems = items.Except(loose).ToArray();
        var hold = new DispatcherTimer(DispatcherPriority.Loaded) { Interval = StripCloseDelay };
        var scrollMotion = new TranslateTransform();
        var forwardScroll = false;
        scrollMotion.Changed += (_, _) =>
        {
            if (forwardScroll && viewport.IsLoaded) viewport.ScrollToHorizontalOffset(scrollMotion.X);
        };
        var queued = false;
        var first = true;
        viewport.Loaded += (_, _) => QueueMeasure();
        viewport.SizeChanged += (_, e) => { if (e.WidthChanged) QueueMeasure(); };
        run.SizeChanged += (_, _) => QueueMeasure();
        viewport.PreviewMouseWheel += (_, _) => StopScroll();
        viewport.PreviewMouseDown += (_, _) => StopScroll();
        viewport.Unloaded += (_, _) =>
        {
            hold.Stop();
            StopScroll();
        };
        hold.Tick += (_, _) => { hold.Stop(); QueueMeasure(); };
        if (plus != null) FitStripPlus(viewport, plus);

        void StopScroll()
        {
            forwardScroll = false;
            scrollMotion.BeginAnimation(TranslateTransform.XProperty, null);
        }

        void QueueMeasure()
        {
            if (queued) return;
            queued = true;
            _ = viewport.Dispatcher.BeginInvoke(DispatcherPriority.Loaded, Measure);
        }

        void Measure()
        {
            queued = false;
            if (!viewport.IsLoaded || viewport.ActualWidth <= 0 ||
                viewport.Template.FindName("PART_ScrollContentPresenter", viewport) is not ScrollContentPresenter content) return;
            var plusRoom = plus == null ? 0 : StripPinWidth + Metrics.tabGap;
            var room = Math.Max(0, viewport.ActualWidth - plusRoom - Metrics.tabRowHold);
            var fixedWidth = fixedItems.Sum(item => item.DesiredSize.Width) + loose.Length * Metrics.tabGap;
            var width = StripPillWidth;
            if (loose.Length != 0)
            {
                width = Math.Clamp((room - fixedWidth) / loose.Length, Metrics.tabMinWidth, StripPillWidth);
                var remaining = stripCloseUntil - Environment.TickCount64;
                if (stripCloseSpace == space && stripCloseWidth is { } held && remaining > 0)
                {
                    width = Math.Min(width, held);
                    hold.Stop();
                    hold.Interval = TimeSpan.FromMilliseconds(remaining);
                    hold.Start();
                }
                foreach (var item in loose)
                    if (item.Width != width) item.Width = width;
            }
            var runWidth = fixedWidth + loose.Length * width;
            var visibleWidth = Math.Min(room, runWidth);
            if (content.Width != visibleWidth) content.Width = visibleWidth;
            var overflows = runWidth > room + .5;
            var reveal = overflows && (overflows != overflow || first && (!sameSpace || changed));
            overflow = overflows;
            viewport.UpdateLayout();
            PlacePill();
            if (reveal && current is { IsVisible: true } && run.IsAncestorOf(current))
            {
                var start = current.TranslatePoint(new Point(), run).X;
                var end = start + current.ActualWidth;
                var origin = first ? (sameSpace ? Math.Clamp(tabScroll, 0, viewport.ScrollableWidth) : 0) : viewport.HorizontalOffset;
                var target = Math.Clamp(start < origin ? start : Math.Max(origin, end - viewport.ViewportWidth), 0, viewport.ScrollableWidth);
                if (sameSpace && changed && Math.Abs(target - origin) > .5 && AddressMotion.Animates(Prefs))
                {
                    forwardScroll = true;
                    scrollMotion.X = origin;
                    Design.Slide(scrollMotion, TranslateTransform.XProperty, target, glide: true);
                }
                else viewport.ScrollToHorizontalOffset(target);
            }
            else if (first && !sameSpace) viewport.ScrollToLeftEnd();
            first = false;
        }

        void PlacePill()
        {
            if (live is not { IsVisible: true } || live.ActualWidth == 0) return;
            var offset = (TranslateTransform)selection.RenderTransform;
            var goal = live.TranslatePoint(new Point(), run).X;
            if (first && previousWidth > 0)
            {
                selection.Width = previousWidth;
                offset.X = previousX;
            }
            var animate = first && changed && previousWidth > 0 && AddressMotion.Animates(Prefs);
            var before = selection.Width;
            if (Math.Abs(before - live.ActualWidth) > .01)
            {
                selection.Width = live.ActualWidth;
                if (animate) selection.BeginAnimation(FrameworkElement.WidthProperty, AddressMotion.Tween(before, live.ActualWidth));
            }
            if (Math.Abs((double)offset.GetAnimationBaseValue(TranslateTransform.XProperty) - goal) > .01)
                Design.Slide(offset, TranslateTransform.XProperty, goal, glide: true, animate: animate);
            Design.Use(selection, Border.BackgroundProperty, (string)live.GetValue(StripLiveFillProperty));
        }
    }

    private void FitStripPlus(ScrollViewer viewport, Button plus)
    {
        plus.Template = Design.QuietPill.Value;
        var scale = new ScaleTransform(.7, 1);
        plus.RenderTransform = scale;
        plus.Content = Symbols.Draw("plus", "Muted", 10);
        void Show()
        {
            var show = viewport.IsMouseOver || plus.IsKeyboardFocused;
            plus.IsHitTestVisible = show;
            AddressMotion.Fade(plus, show ? 1 : 0, Prefs);
            var from = scale.ScaleX;
            scale.ScaleX = show ? 1 : .7;
            if (plus.IsLoaded && AddressMotion.Animates(Prefs))
                scale.BeginAnimation(ScaleTransform.ScaleXProperty, AddressMotion.Tween(from, scale.ScaleX));
        }
        viewport.MouseEnter += (_, _) => Show();
        viewport.MouseLeave += (_, _) => Show();
        plus.IsKeyboardFocusedChanged += (_, _) => Show();
        Show();
    }

    private static void StripSelectionEdge(Button button)
    {
        AutomationProperties.SetItemStatus(button, "Selected");
        button.Loaded += (_, _) =>
        {
            var ink = ((Brush)button.FindResource("Ink")).CloneCurrentValue();
            if (!SystemParameters.HighContrast) ink.Opacity = .35;
            button.BorderBrush = ink;
        };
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
        Tab tab, bool selected)
    {
        var blank = tab.Url == Address.Blank && !tab.Private;
        var live = tab == Active;
        var title = row.Children.OfType<PullRequestTitlePanel>().Single();
        var text = title.Children.OfType<TextBlock>().Single();
        text.Margin = new Thickness(blank ? 0 : StripGap, 0, StripGap, 0);
        var other = row.Children.OfType<FrameworkElement>()
            .Where(item => item != mark && item != title && item != cross).ToArray();
        foreach (var sign in other) sign.Measure(new Size(double.PositiveInfinity, 28));
        var signsWidth = other.Sum(sign => sign.DesiredSize.Width + StripGap);
        var canClose = cross.Visibility != Visibility.Collapsed;
        var timer = new DispatcherTimer(DispatcherPriority.Input) { Interval = StripCloseDelay };
        var narrow = false;
        var dwelled = false;
        var glyph = (UIElement)cross.Content;
        cross.Content = null;
        var drawnCross = new Border
        {
            Child = glyph, Width = 15, Height = 15,
            CornerRadius = new CornerRadius(8), IsHitTestVisible = false
        };
        Design.Use(drawnCross, Border.BackgroundProperty, "Wash");
        var loading = web.GetValueOrDefault(tab.Id)?.Loading == true;
        var trailingRing = loading ? SidebarLoadingRing() : null;
        var compactRing = loading ? SidebarLoadingRing() : null;
        if (compactRing != null) row.Children.Insert(0, compactRing);
        var slot = new Grid();
        slot.Children.Add(drawnCross);
        if (trailingRing != null) slot.Children.Add(trailingRing);
        cross.Content = slot;
        cross.Opacity = 1;
        cross.Height = cross.MinHeight = button.Height = 28;
        cross.Template = Design.SidebarSelection.Value;
        cross.ToolTip = "Close tab";
        button.SetValue(FlexibleTabProperty, true);
        button.Width = StripPillWidth;
        button.VerticalAlignment = VerticalAlignment.Center;
        button.Tag = new CornerRadius(9);
        button.Template = Design.SidebarSelection.Value;
        if (browser.Selection.Contains(tab.Id)) StripSelectionEdge(button);
        button.Margin = new Thickness(0, 0, Metrics.tabGap, 0);
        button.Loaded += (_, _) => { if (button.IsMouseOver) StartDwell(); };
        button.SizeChanged += (_, args) => { if (args.WidthChanged) Layout(); };
        button.MouseEnter += (_, _) => { StartDwell(); Display(); };
        button.MouseLeave += (_, _) => { timer.Stop(); dwelled = false; Display(); };
        button.Unloaded += (_, _) => { timer.Stop(); dwelled = false; };
        cross.IsKeyboardFocusedChanged += (_, _) => Display();
        cross.Click += (_, _) => HoldWidth();
        button.PreviewMouseDown += (_, args) => { if (args.ChangedButton == MouseButton.Middle) HoldWidth(); };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            dwelled = button.IsMouseOver && narrow && live;
            Display();
        };
        Layout();
        if (live) WatchTabReading(button, tab, () => !narrow);

        void HoldWidth()
        {
            stripCloseSpace = browser.Space.Id;
            stripCloseWidth = button.Width;
            stripCloseUntil = Environment.TickCount64 + (long)StripCloseDelay.TotalMilliseconds;
        }

        void StartDwell()
        {
            if (narrow && live && canClose && !dwelled) timer.Start();
        }

        void Layout()
        {
            var room = button.Width - StripFixed - signsWidth + (blank ? StripMark + StripGap : 0);
            narrow = room < StripTitleRoom;
            if (!narrow) { timer.Stop(); dwelled = false; }
            else if (button.IsMouseOver) StartDwell();
            button.Padding = narrow ? new Thickness(0) : new Thickness(11, 0, 0, 0);
            row.LastChildFill = !narrow;
            title.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
            foreach (var sign in other) sign.Visibility = title.Visibility;
            button.ToolTip = narrow ? tab.Label : null;
            button.SetValue(StripLiveFillProperty, narrow && Design.IsDark(Prefs.Look) ? "PinLive" : "Wash");
            Display();
        }

        void Display()
        {
            var hovering = button.IsMouseOver;
            Design.Use(text, TextBlock.ForegroundProperty, live || Prefs.HighContrastTabs ? "Ink" :
                hovering ? "RowHoverText" : "Muted");
            if (live) button.Background = Brushes.Transparent;
            else if (selected || hovering || narrow)
                Design.Use(button, Control.BackgroundProperty, selected ? "Wash" : hovering ? "Hover" : "Tile");
            else button.Background = Brushes.Transparent;
            var showCross = canClose && (cross.IsKeyboardFocused || (narrow ? dwelled : hovering));
            var beside = Metrics.tabCrossBeside(button.Width);
            var replace = narrow && showCross && !beside;
            var centered = narrow ? new Thickness(Math.Max(0, (button.Width - StripMark) / 2), 0, 0, 0) : new Thickness(0);
            mark.Visibility = replace || (narrow ? loading : blank) ? Visibility.Collapsed : Visibility.Visible;
            mark.Margin = centered;
            if (compactRing != null)
            {
                compactRing.Margin = centered;
                compactRing.Visibility = narrow && !replace ? Visibility.Visible : Visibility.Collapsed;
            }
            if (trailingRing != null)
                trailingRing.Visibility = !narrow && !showCross ? Visibility.Visible : Visibility.Collapsed;
            cross.Width = narrow ? beside ? 20 : 22 : 30;
            cross.Margin = new Thickness(0, 0, narrow ? replace ? (button.Width - cross.Width) / 2 : 5 : 0, 0);
            cross.Visibility = narrow && !showCross ? Visibility.Collapsed : Visibility.Visible;
            cross.IsHitTestVisible = showCross;
            cross.IsTabStop = canClose;
            AddressMotion.Fade(drawnCross, showCross ? 1 : 0, Prefs);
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

    // Side.swift LiveMatch moves only the highlighted ground. Use coordinates
    // inside the scroll content so restoring its offset does not move the label.
    private (Button Row, Guid Space, Guid Tab, bool Icons)? sidebarSelection;
    private (Rect Bounds, Guid Space, Guid Tab, bool Icons, bool Moving)? previousSelection;

    private void RememberSidebarSelection()
    {
        if (sidebarSelection is { } current && current.Row.IsVisible &&
            tabScroller?.Content is FrameworkElement run && run.IsAncestorOf(current.Row) &&
            current.Row.Template.FindName("Surface", current.Row) is Border { ActualWidth: > 0 } surface)
        {
            var bounds = surface.TransformToAncestor(run).TransformBounds(new Rect(surface.RenderSize));
            previousSelection = (bounds, current.Space, current.Tab, current.Icons,
                surface.RenderTransform is TransformGroup group && group.Children.Any(child => child.HasAnimatedProperties));
        }
        else if (sidebarSelection == null) previousSelection = null;
        sidebarSelection = null;
    }

    private void MatchSidebarSelection(Button row, Guid id)
    {
        sidebarSelection = (row, browser.Space.Id, id, icons);
        if (previousSelection is not { } last || last.Space != browser.Space.Id || last.Icons != icons ||
            last.Tab == id && !last.Moving || !Design.MotionAllowed || SystemParameters.HighContrast) return;

        row.Loaded += SlideGround;
        void SlideGround(object sender, RoutedEventArgs args)
        {
            row.Loaded -= SlideGround;
            if (sidebarSelection?.Row != row || tabScroller?.Content is not FrameworkElement run ||
                !run.IsAncestorOf(row) || row.Template.FindName("Surface", row) is not Border
                    { ActualWidth: > 0, ActualHeight: > 0 } surface) return;
            var at = surface.TranslatePoint(default, run);
            var delta = last.Bounds.TopLeft - at;
            if (Math.Abs(delta.Y) > tabScroller.ActualHeight) return;
            var scale = new ScaleTransform();
            var offset = new TranslateTransform(delta.X, delta.Y);
            surface.RenderTransform = new TransformGroup { Children = { scale, offset } };
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, Design.Settle(last.Bounds.Width / surface.ActualWidth, 1, glide: true));
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, Design.Settle(last.Bounds.Height / surface.ActualHeight, 1, glide: true));
            Design.Slide(offset, TranslateTransform.XProperty, 0, glide: true);
            Design.Slide(offset, TranslateTransform.YProperty, 0, glide: true);
        }
    }

    private void WatchTabReading(Button button, Tab tab, Func<bool>? show = null)
    {
        if (!Prefs.ShowsReading) return;
        var fill = new TabReadingFill
        {
            IsHitTestVisible = false,
            Opacity = SystemParameters.HighContrast ? .24 : .055
        };
        AutomationProperties.SetAutomationId(fill, "TabReadingFill");
        Design.Use(fill, Border.BackgroundProperty, "Ink");
        fill.SetBinding(Border.CornerRadiusProperty, new Binding(nameof(FrameworkElement.Tag)) { Source = button });
        TabPage? page = null;
        button.Loaded += (_, _) =>
        {
            // The strip and split rows can replace the template before they load.
            if (button.Template.FindName("Surface", button) is Border { Child: null } surface)
                surface.Child = fill;
            page = web.GetValueOrDefault(tab.Id);
            if (page != null) page.ReadingProgressChanged += Refresh;
            fill.Show(page?.ReadingProgress ?? 0, animate: false);
            UpdateVisibility();
        };
        button.Unloaded += (_, _) =>
        {
            if (page != null) page.ReadingProgressChanged -= Refresh;
            page = null;
        };
        if (show != null) button.SizeChanged += (_, _) => UpdateVisibility();

        void Refresh() => fill.Show(page?.ReadingProgress ?? 0, AddressMotion.Animates(Prefs));
        void UpdateVisibility() => fill.Visibility = show?.Invoke() == false ? Visibility.Hidden : Visibility.Visible;
    }
}

internal sealed class TabReadingFill : Border
{
    private static readonly DependencyProperty FractionProperty = DependencyProperty.Register(
        nameof(Fraction), typeof(double), typeof(TabReadingFill),
        new FrameworkPropertyMetadata(0d, FrameworkPropertyMetadataOptions.AffectsRender));

    internal double Fraction => (double)GetValue(FractionProperty);

    internal void Show(double fraction, bool animate)
    {
        var before = Fraction;
        SetValue(FractionProperty, fraction);
        BeginAnimation(FractionProperty, animate ? AddressMotion.Tween(before, fraction) : null);
    }

    protected override void OnRender(DrawingContext drawingContext)
    {
        if (Fraction <= 0) return;
        drawingContext.PushClip(new RectangleGeometry(new Rect(0, 0, ActualWidth * Fraction, ActualHeight)));
        base.OnRender(drawingContext);
        drawingContext.Pop();
    }
}
