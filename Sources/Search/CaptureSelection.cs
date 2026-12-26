using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

/// Native overlay above the composition control. A selection cannot become
/// a click in the page, and the overlay is absent from every WebView2 frame.
internal sealed class CaptureSelection
{
    private readonly BrowserWindow owner;
    private readonly TabPage page;
    private readonly CoreWebView2 core;
    private readonly Grid surface = new() { ClipToBounds = true, Focusable = true };
    private readonly Canvas hit = new() { Background = Brushes.Transparent, Cursor = Cursors.Cross };
    private readonly System.Windows.Shapes.Path shade = new() { IsHitTestVisible = false };
    private readonly Border frame = new() { BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(6), IsHitTestVisible = false };
    private readonly Border outline = new() { BorderThickness = new Thickness(2) };
    private readonly Brush elementFill;
    private readonly Brush areaFill;
    private readonly Border tag = new() { CornerRadius = new CornerRadius(5), Padding = new Thickness(7, 2, 7, 2), IsHitTestVisible = false };
    private readonly TextBlock label = new() { FontSize = 11, Foreground = Brushes.White, TextTrimming = TextTrimming.CharacterEllipsis };
    private readonly CancellationTokenSource stop = new();
    private readonly TaskCompletionSource<CaptureResult?> finished = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private Point? start;
    private bool dragging;
    private bool taking;
    private int movement;
    private Point? queuedPoint;
    private Task inspection = Task.CompletedTask;

    internal Task<CaptureResult?> Completion => finished.Task;
    internal bool IsVisible => surface.IsVisible;
    internal string? OutlineText => tag.Visibility == Visibility.Visible ? label.Text : null;

    internal CaptureSelection(BrowserWindow owner, TabPage page)
    {
        this.owner = owner;
        this.page = page;
        core = page.Core!;
        var dark = Design.IsDark(owner.Prefs.Look);
        var accent = SystemParameters.WindowGlassColor;
        var colour = Color.FromRgb(accent.R, accent.G, accent.B);
        outline.BorderBrush = tag.Background = new SolidColorBrush(colour);
        Brush Fill(byte opacity) => new SolidColorBrush(Color.FromArgb(opacity, colour.R, colour.G, colour.B));
        elementFill = Fill(dark ? (byte)61 : (byte)31);
        areaFill = Fill(dark ? (byte)36 : (byte)20);
        outline.CornerRadius = new CornerRadius(4);
        frame.BorderBrush = new SolidColorBrush(Color.FromArgb(dark ? (byte)128 : (byte)89, 0, 0, 0));
        frame.Child = new Border
        {
            Child = outline, BorderBrush = new SolidColorBrush(Color.FromArgb(230, 255, 255, 255)),
            BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(5)
        };
        shade.Fill = new SolidColorBrush(Color.FromArgb(dark ? (byte)102 : (byte)56, 0, 0, 0));
        tag.Child = label;
        hit.Children.Add(shade);
        hit.Children.Add(frame);
        hit.Children.Add(tag);
        HideOutline();
        surface.Children.Add(hit);

        var actions = new WrapPanel { VerticalAlignment = VerticalAlignment.Center };
        var hint = new TextBlock { Text = "Drag an area or click an element", Foreground = Brushes.Gainsboro, FontSize = 12,
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(7, 0, 10, 0) };
        actions.Children.Add(hint);
        Button Choice(string text, Action run)
        {
            var button = Design.Button(text, text, run);
            button.Background = Brushes.White;
            button.Foreground = Brushes.Black;
            button.FontSize = 12;
            button.Margin = new Thickness(3, 0, 3, 0);
            button.Cursor = Cursors.Hand;
            button.Tag = new CornerRadius(7);
            return button;
        }
        actions.Children.Add(Choice("Visible Area", () => _ = Take(CaptureKind.Visible)));
        actions.Children.Add(Choice("Whole Page", () => _ = Take(CaptureKind.Page)));
        var cancel = Choice("esc", Cancel);
        cancel.Background = Brushes.Transparent;
        cancel.Foreground = Brushes.Silver;
        cancel.ToolTip = "Cancel capture";
        actions.Children.Add(cancel);
        var bar = new Border
        {
            Child = actions, Padding = new Thickness(5), CornerRadius = new CornerRadius(10),
            VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Center,
            Margin = new Thickness(8, 12, 8, 0), Background = new SolidColorBrush(Color.FromArgb(235, 23, 23, 23)),
            BorderBrush = new SolidColorBrush(Color.FromArgb(40, 255, 255, 255)), BorderThickness = new Thickness(1)
        };
        surface.Children.Add(bar);
        hit.MouseLeftButtonDown += (_, args) =>
        {
            Press(args.GetPosition(hit));
            hit.CaptureMouse();
            args.Handled = true;
        };
        hit.MouseMove += (_, args) => _ = Move(args.GetPosition(hit));
        hit.MouseLeftButtonUp += (_, args) =>
        {
            var point = args.GetPosition(hit);
            if (hit.IsMouseCaptured) hit.ReleaseMouseCapture();
            args.Handled = true;
            _ = Release(point);
        };
        hit.MouseLeave += (_, _) => { if (start == null) HideOutline(); };
        hit.MouseRightButtonDown += (_, args) => { args.Handled = true; Cancel(); };
    }

    internal void Show()
    {
        page.CaptureHost.Children.Add(surface);
        Panel.SetZIndex(surface, 100);
        page.View.IsVisibleChanged += VisibilityChanged;
        core.NavigationStarting += NavigationStarting;
        owner.Closed += Closed;
        if (owner.IsActive) surface.Focus();
    }

    private void VisibilityChanged(object sender, DependencyPropertyChangedEventArgs args)
    {
        if (!page.View.IsVisible) Cancel();
    }

    private void NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs args) => Cancel();
    private void Closed(object? sender, EventArgs args) => Cancel();

    internal void Cancel()
    {
        if (finished.Task.IsCompleted) return;
        stop.Cancel();
        Finish(null);
    }

    private void Finish(CaptureResult? result)
    {
        if (finished.Task.IsCompleted) return;
        if (hit.IsMouseCaptured) hit.ReleaseMouseCapture();
        page.CaptureHost.Children.Remove(surface);
        page.View.IsVisibleChanged -= VisibilityChanged;
        owner.Closed -= Closed;
        try { core.NavigationStarting -= NavigationStarting; }
        catch (Exception error) when (error is InvalidOperationException or COMException) { }
        owner.EndCapture(this);
        finished.TrySetResult(result);
        stop.Dispose();
    }

    private void HideOutline()
    {
        movement++;
        queuedPoint = null;
        shade.Visibility = tag.Visibility = frame.Visibility = Visibility.Collapsed;
    }

    private void Outline(CaptureRect rect, string? caption)
    {
        Canvas.SetLeft(frame, rect.X - 2);
        Canvas.SetTop(frame, rect.Y - 2);
        frame.Width = rect.Width + 4;
        frame.Height = rect.Height + 4;
        frame.Visibility = Visibility.Visible;
        outline.Background = caption == null ? areaFill : elementFill;
        if (caption != null)
        {
            label.Text = caption;
            tag.MaxWidth = Math.Max(80, hit.ActualWidth - Math.Max(rect.X, 0) - 16);
            Canvas.SetLeft(tag, Math.Max(4, rect.X + 2));
            Canvas.SetTop(tag, rect.Y >= 26 ? rect.Y - 21 : Math.Max(3, rect.Y + 3));
            tag.Visibility = Visibility.Visible;
            return;
        }
        tag.Visibility = Visibility.Collapsed;
        shade.Data = new CombinedGeometry(GeometryCombineMode.Exclude,
            new RectangleGeometry(new Rect(0, 0, hit.ActualWidth, hit.ActualHeight)),
            new RectangleGeometry(new Rect(rect.X, rect.Y, rect.Width, rect.Height)));
        shade.Visibility = Visibility.Visible;
    }

    internal void Press(Point point)
    {
        if (taking || finished.Task.IsCompleted) return;
        movement++;
        queuedPoint = null;
        start = point;
        dragging = false;
    }

    internal Task Move(Point point)
    {
        if (taking || finished.Task.IsCompleted) return Task.CompletedTask;
        if (start is { } origin)
        {
            if (!dragging && (point - origin).LengthSquared < 16) return Task.CompletedTask;
            dragging = true;
            Outline(CaptureRect.Between(origin.X, origin.Y, point.X, point.Y), null);
            return Task.CompletedTask;
        }
        queuedPoint = point;
        // A second move may arrive while WebView2 is still resolving the first.
        // Share the pending task so awaiting either move observes the latest hit.
        if (inspection.IsCompleted) inspection = InspectPointer();
        return inspection;
    }

    private async Task InspectPointer()
    {
        while (queuedPoint is { } next && !taking && start == null && !finished.Task.IsCompleted)
        {
            queuedPoint = null;
            var revision = ++movement;
            var element = await page.ElementAt(next);
            if (revision != movement || finished.Task.IsCompleted || queuedPoint != null) continue;
            if (element == null) HideOutline();
            else Outline(element.View, element.Label);
        }
    }

    internal async Task Release(Point point)
    {
        if (start is not { } origin || taking || finished.Task.IsCompleted) return;
        start = null;
        var area = CaptureRect.Between(origin.X, origin.Y, point.X, point.Y);
        if (dragging || (point - origin).LengthSquared >= 16)
        {
            dragging = false;
            if (area.Width < 4 || area.Height < 4) { HideOutline(); return; }
            await Take(CaptureKind.Area, area);
        }
        else if (await page.ElementAt(point) is { } element) await Take(CaptureKind.Element, element.View);
    }

    private async Task Take(CaptureKind kind, CaptureRect area = default)
    {
        if (taking || finished.Task.IsCompleted) return;
        taking = true;
        surface.Visibility = Visibility.Collapsed;
        CaptureResult? result = null;
        try
        {
            if (!owner.IsCaptureTarget(page)) return;
            var image = await page.CapturePage(kind, area, stop.Token);
            if (finished.Task.IsCompleted || !owner.IsCaptureTarget(page)) return;
            if (image == null) { owner.Status("Nothing there to capture."); return; }
            result = await owner.PublishCapture(image, page.Tab.Private);
        }
        catch (OperationCanceledException) { }
        catch (Exception error) when (error is InvalidOperationException or ArgumentException or IOException or
            NotSupportedException or COMException or TimeoutException or JsonException or KeyNotFoundException or
            FormatException or UnauthorizedAccessException)
        {
            if (!owner.IsClosed && !finished.Task.IsCompleted) owner.Status("Couldn’t capture this page.");
        }
        finally { Finish(result); }
    }
}
