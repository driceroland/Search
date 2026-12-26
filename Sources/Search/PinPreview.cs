using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private Popup? tabPreview;
    private Button? previewAnchor;
    private long lastPreview;

    private void AttachPreview(Button anchor, Tab tab)
    {
        if (!Prefs.Previews(tab) || browser.Space.Panes.Contains(tab.Id)) return;
        anchor.ToolTip = null;
        anchor.MouseEnter += async (_, _) =>
        {
            if (MousePressed || !IsActive) return;
            HideTabPreview();
            previewAnchor = anchor;
            var delay = lastPreview != 0 && Environment.TickCount64 - lastPreview < 300 ? 80 : 600;
            await Task.Delay(delay);
            if (!Ready()) return;
            var card = PreviewCard(tab);
            if (!Ready()) return;
            tabPreview = CardPopup(anchor, card, interactive: false);
            tabPreview.IsOpen = true;

            bool Ready() => previewAnchor == anchor && !closed && anchor.IsVisible && anchor.IsMouseOver &&
                IsActive && !MousePressed && Prefs.Previews(tab) && !browser.Space.Panes.Contains(tab.Id);
        };
        anchor.MouseLeave += (_, _) => { if (previewAnchor == anchor) HideTabPreview(); };
        anchor.Unloaded += (_, _) => { if (previewAnchor == anchor) HideTabPreview(); };
    }

    private static bool MousePressed => Mouse.LeftButton == MouseButtonState.Pressed ||
        Mouse.RightButton == MouseButtonState.Pressed || Mouse.MiddleButton == MouseButtonState.Pressed;

    private void HideTabPreview()
    {
        previewAnchor = null;
        if (tabPreview is null) return;
        tabPreview.IsOpen = false;
        tabPreview = null;
        lastPreview = Environment.TickCount64;
    }

    private Popup CardPopup(FrameworkElement anchor, Border card, bool interactive)
    {
        var below = top && folderPopup is null;
        var left = !below && Prefs.SidebarOnRight;
        return new Popup
        {
            PlacementTarget = anchor, Child = card, AllowsTransparency = true,
            Placement = below ? PlacementMode.Bottom : left ? PlacementMode.Left : PlacementMode.Right,
            HorizontalOffset = below ? 0 : left ? -4 : 4, VerticalOffset = below ? 4 : 0,
            StaysOpen = true, Focusable = false, IsHitTestVisible = interactive
        };
    }

    private Border CardBorder(FrameworkElement child)
    {
        var card = new Border
        {
            CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1),
            Child = child, SnapsToDevicePixels = true
        };
        Design.Apply(card, Prefs.Look);
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        return card;
    }

    internal Border PreviewCard(Tab tab)
    {
        const double width = 260;
        var body = new StackPanel { Width = width };
        var page = web.GetValueOrDefault(tab.Id);
        if (!tab.Private && page is not null && page.PreviewImage is { } picture)
        {
            var image = new Image
            {
                Source = picture, Width = width, Height = width * .62, Stretch = Stretch.UniformToFill,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top
            };
            image.Clip = new RectangleGeometry(new Rect(0, 0, width, width * .62 + 10), 9, 9);
            body.Children.Add(image);
        }
        var asleep = page is null || page.Core?.IsSuspended == true;
        var host = Uri.TryCreate(tab.Url, UriKind.Absolute, out var address) ? address.Host : "";
        var title = Design.Text(string.IsNullOrEmpty(tab.Title) ? tab.Label : tab.Title, "Ink", 12);
        title.TextWrapping = TextWrapping.Wrap;
        title.MaxHeight = 34;
        title.FontWeight = FontWeights.Medium;
        title.Margin = new Thickness(11, 9, 11, 3);
        body.Children.Add(title);
        var count = asleep ? null : Unread.Glance(tab.Title, host);
        var detail = Design.Text(string.Join(" · ", new[] { host, asleep ? "Asleep" : count == null ? "" : count + " unread" }
            .Where(item => item.Length > 0)), "Muted", 11);
        detail.Margin = new Thickness(11, 0, 11, 9);
        body.Children.Add(detail);
        return CardBorder(body);
    }

    private Border WithUnreadBadge(Tab tab, Border icon)
    {
        if (!tab.IsPin || !Prefs.ShowPinCounts || tab.Waiting || tab.PutDown ||
            web.GetValueOrDefault(tab.Id)?.Core?.IsSuspended == true || Unread.Count(tab.Title) is not { } count) return icon;
        var text = new TextBlock { Text = count, FontWeight = FontWeights.Bold, FontSize = 7.2,
            Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };
        var mark = new Border
        {
            Child = text, IsHitTestVisible = false, MinWidth = 13, MinHeight = 13, Padding = new Thickness(2, 0, 2, 0),
            CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1),
            Background = new SolidColorBrush(Color.FromRgb(237, 61, 54))
        };
        Design.Use(mark, Border.BorderBrushProperty, "Tile");
        AutomationProperties.SetName(mark, count + " unread");
        mark.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        var canvas = new Canvas { Width = 16, Height = 16 };
        canvas.Children.Add(icon);
        canvas.Children.Add(mark);
        Canvas.SetLeft(mark, 18 - mark.DesiredSize.Width / 2);
        Canvas.SetTop(mark, -7);
        return new Border { Child = canvas, Width = 16, Height = 16 };
    }
}
