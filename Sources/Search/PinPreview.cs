using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Documents;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const double PreviewWidth = 260;
    private HwndSource? tabPreview;
    private Button? previewAnchor;
    private Button? shownPreviewAnchor;
    private bool previewFromFolder;
    private bool shownPreviewFromFolder;
    private int previewRequest;
    private int previewDeparture;
    private bool monitoringHoverInput;

    internal bool CanPreviewTab(Tab tab, bool fromFolder = false) =>
        (Prefs.Previews(tab) || fromFolder && Prefs.PinPreviews && Prefs.TabPreviews) &&
        tab != Active && !browser.Space.Panes.Contains(tab.Id);

    private void AttachPreview(Button anchor, Tab tab, bool fromFolder = false)
    {
        if (!CanPreviewTab(tab, fromFolder)) return;
        anchor.ToolTip = null;
        anchor.MouseEnter += async (_, _) =>
        {
            if (!Ready()) return;
            previewDeparture++;
            var request = ++previewRequest;
            if (shownPreviewAnchor == anchor)
            {
                previewAnchor = null;
                return;
            }
            previewAnchor = anchor;
            previewFromFolder = fromFolder;
            UpdateHoverInput();
            await Task.Delay(tabPreview is null ? 600 : 80);
            if (request != previewRequest || previewAnchor != anchor) return;
            if (!Ready())
            {
                HideTabPreview();
                return;
            }
            CloseTabPreview();
            var side = top && !fromFolder ? Dock.Bottom : Prefs.SidebarOnRight ? Dock.Left : Dock.Right;
            tabPreview = ShowHoverCard(anchor, PreviewCard(tab), side, interactive: false);
            shownPreviewAnchor = tabPreview is null ? null : anchor;
            shownPreviewFromFolder = fromFolder;
            previewAnchor = null;
            UpdateHoverInput();
        };
        anchor.MouseLeave += (_, _) => LeavePreview(anchor);
        anchor.Unloaded += (_, _) =>
        {
            if (previewAnchor == anchor) LeavePreview(anchor);
            if (shownPreviewAnchor == anchor) CloseTabPreview();
            UpdateHoverInput();
        };

        bool Ready() => !closed && IsActive && anchor.IsVisible && anchor.IsMouseOver &&
            !MousePressed && (nameEditor is null || anchor.Content != nameEditor) &&
            (!fromFolder || folderPopup is not null) && CanPreviewTab(tab, fromFolder);
    }

    private static bool MousePressed => Mouse.LeftButton == MouseButtonState.Pressed ||
        Mouse.RightButton == MouseButtonState.Pressed || Mouse.MiddleButton == MouseButtonState.Pressed ||
        Mouse.XButton1 == MouseButtonState.Pressed || Mouse.XButton2 == MouseButtonState.Pressed;

    private async void LeavePreview(Button anchor)
    {
        var wasWaiting = previewAnchor == anchor;
        if (wasWaiting) CancelTabPreview();
        UpdateHoverInput();
        if (previewAnchor is not null || !wasWaiting && shownPreviewAnchor != anchor) return;
        var departure = ++previewDeparture;
        await Task.Delay(120);
        if (departure == previewDeparture) HideTabPreview();
    }

    private void HideTabPreview()
    {
        CancelTabPreview();
        CloseTabPreview();
        UpdateHoverInput();
    }

    private void CancelTabPreview()
    {
        previewRequest++;
        previewAnchor = null;
        previewFromFolder = false;
    }

    private void CloseTabPreview()
    {
        previewDeparture++;
        shownPreviewAnchor = null;
        shownPreviewFromFolder = false;
        var preview = tabPreview;
        tabPreview = null;
        preview?.Dispose();
    }

    private void UpdateHoverInput()
    {
        var needed = previewAnchor is not null || tabPreview is not null || folderAnchor is not null;
        if (needed == monitoringHoverInput) return;
        monitoringHoverInput = needed;
        if (needed) InputManager.Current.PreProcessInput += HoverInput;
        else InputManager.Current.PreProcessInput -= HoverInput;
    }

    private void HoverInput(object sender, PreProcessInputEventArgs args)
    {
        var input = args.StagingItem.Input;
        if (input.RoutedEvent == Keyboard.PreviewKeyDownEvent)
        {
            HideHoverCards();
            return;
        }
        if (input.RoutedEvent != Mouse.PreviewMouseDownEvent && input.RoutedEvent != Mouse.PreviewMouseWheelEvent) return;
        var over = Mouse.DirectlyOver as Visual;
        if (input is MouseButtonEventArgs { ChangedButton: MouseButton.Left } && OverPreviewSpeaker(over)) return;
        if (over is not null && PresentationSource.FromVisual(over) == folderPopup && folderPopup is not null)
            HideTabPreview();
        else HideHoverCards();
    }

    private static bool OverPreviewSpeaker(Visual? over)
    {
        for (var item = over; item is not null; item = VisualTreeHelper.GetParent(item) as Visual)
            if (item is Button button) return button.DataContext == tileControl && button.ToolTip is "Mute tab" or "Unmute tab";
        return false;
    }

    internal static Rect HoverCardPlacement(Rect anchor, Rect area, Size size, Dock side, double gap, double shadow,
        double topOverlap, bool preferClearSide = false)
    {
        const double inset = 4;
        var away = gap - shadow;
        var width = Math.Min(size.Width, area.Width - 2 * inset);
        var height = Math.Min(size.Height, area.Height - 2 * inset);
        var left = anchor.Left - away - width;
        var right = anchor.Right + away;
        if (preferClearSide)
        {
            if (side == Dock.Left && left < area.Left + inset && right + width <= area.Right - inset)
                side = Dock.Right;
            else if (side == Dock.Right && right + width > area.Right - inset && left >= area.Left + inset)
                side = Dock.Left;
        }
        var x = side == Dock.Bottom ? anchor.Left - shadow : side == Dock.Left ? left : right;
        var y = side == Dock.Bottom ? anchor.Bottom + away : anchor.Top - topOverlap - shadow;
        var minX = area.Left + inset;
        var minY = area.Top + inset;
        return new Rect(minX + Math.Clamp(x - minX, 0, area.Width - 2 * inset - width),
            minY + Math.Clamp(y - minY, 0, area.Height - 2 * inset - height), width, height);
    }

    internal HwndSource? ShowHoverCard(FrameworkElement anchor, Border card, Dock side, bool interactive)
    {
        if (PresentationSource.FromVisual(anchor) is null || anchor.ActualWidth <= 0 || anchor.ActualHeight <= 0) return null;
        var bounds = HoverScreenBounds(anchor);
        if (bounds.IsEmpty) return null;
        var monitor = System.Windows.Forms.Screen.FromPoint(
            new System.Drawing.Point((int)(bounds.Left + bounds.Width / 2), (int)(bounds.Top + bounds.Height / 2)));
        var work = monitor.WorkingArea;

        // Start on the anchor's monitor so the card uses that monitor's DPI, even if the owner spans two displays.
        // The owned HWND stays above the composition web view and never asks for focus.
        const int noActivate = 0x08000000, toolWindow = 0x00000080, transparent = 0x00000020;
        var source = new HwndSource(new HwndSourceParameters("Search hover card")
        {
            ParentWindow = new WindowInteropHelper(this).Handle,
            WindowStyle = unchecked((int)0x80000000), // WS_POPUP.
            ExtendedWindowStyle = noActivate | toolWindow | (interactive ? 0 : transparent),
            UsesPerPixelOpacity = true,
            PositionX = work.Left, PositionY = work.Top, Width = 1, Height = 1
        });
        var dpi = source.CompositionTarget?.TransformToDevice ?? Matrix.Identity;
        var area = ToDip(new Rect(work.Left, work.Top, work.Width, work.Height));
        if (area.Width <= 8 || area.Height <= 8)
        {
            source.Dispose();
            return null;
        }

        var shadow = SystemParameters.HighContrast ? 0 : 7;
        if (shadow > 0) card.Effect = new DropShadowEffect { BlurRadius = 9, ShadowDepth = 2, Direction = 270, Opacity = .23 };
        card.MaxWidth = Math.Min(card.MaxWidth, Math.Max(0, area.Width - 8 - 2 * shadow));
        card.MaxHeight = Math.Min(card.MaxHeight, Math.Max(0, area.Height - 8 - 2 * shadow));
        var surface = new Border
        {
            Child = card, Padding = new Thickness(shadow), IsHitTestVisible = interactive,
            MaxWidth = area.Width - 8, MaxHeight = area.Height - 8, ClipToBounds = true
        };
        KeyboardNavigation.SetTabNavigation(surface, KeyboardNavigationMode.None);
        KeyboardNavigation.SetDirectionalNavigation(surface, KeyboardNavigationMode.None);
        source.RootVisual = surface;
        surface.Measure(new Size(surface.MaxWidth, surface.MaxHeight));
        var frame = HoverCardPlacement(ToDip(bounds), area, surface.DesiredSize, side, gap: interactive ? 6 : 10,
            shadow: shadow, topOverlap: interactive ? 6 : 4,
            preferClearSide: !interactive && PresentationSource.FromVisual(anchor) == folderPopup);
        source.AddHook((nint _, int message, nint _, nint _, ref bool handled) =>
        {
            if (message == 0x0021) // WM_MOUSEACTIVATE.
            {
                handled = true;
                return 3; // MA_NOACTIVATE still delivers the click.
            }
            if (!interactive && message == 0x0084) // WM_NCHITTEST.
            {
                handled = true;
                return -1; // HTTRANSPARENT.
            }
            return 0;
        });
        if (!interactive && HoverCardAnimates(Prefs))
            surface.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(120)) { FillBehavior = FillBehavior.Stop });
        if (!ShowHoverHwnd(source.Handle, 0, (int)Math.Round(frame.X * dpi.M11), (int)Math.Round(frame.Y * dpi.M22),
            (int)Math.Ceiling(frame.Width * dpi.M11), (int)Math.Ceiling(frame.Height * dpi.M22),
            0x0050)) // SWP_SHOWWINDOW | SWP_NOACTIVATE.
        {
            source.Dispose();
            return null;
        }
        return source;

        Rect ToDip(Rect rect) => new(rect.X / dpi.M11, rect.Y / dpi.M22, rect.Width / dpi.M11, rect.Height / dpi.M22);
    }

    internal static bool HoverCardAnimates(Preferences prefs) => !prefs.InstantMotion && SystemParameters.ClientAreaAnimation;

    private static Rect HoverScreenBounds(FrameworkElement element)
    {
        var bounds = new Rect(element.PointToScreen(new Point()), element.PointToScreen(new Point(element.ActualWidth, element.ActualHeight)));
        for (var parent = VisualTreeHelper.GetParent(element) as Visual; parent is not null;
            parent = VisualTreeHelper.GetParent(parent) as Visual)
        {
            if (parent is not FrameworkElement { ClipToBounds: true } && parent is not ScrollContentPresenter) continue;
            var clip = (FrameworkElement)parent;
            bounds.Intersect(new Rect(clip.PointToScreen(new Point()), clip.PointToScreen(new Point(clip.ActualWidth, clip.ActualHeight))));
            if (bounds.IsEmpty) break;
        }
        return bounds;
    }

    [DllImport("user32.dll", EntryPoint = "SetWindowPos")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool ShowHoverHwnd(nint window, nint insertAfter, int x, int y, int width, int height, uint flags);

    private Border CardBorder(FrameworkElement child)
    {
        var card = new RoundedHoverCard
        {
            CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1),
            Child = child, SnapsToDevicePixels = true
        };
        card.SetValue(TextElement.FontFamilyProperty, FontFamily);
        Design.Apply(card, Prefs.Look);
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        return card;
    }

    private sealed class RoundedHoverCard : Border
    {
        protected override Size ArrangeOverride(Size size)
        {
            var arranged = base.ArrangeOverride(size);
            Clip = new RectangleGeometry(new Rect(arranged), CornerRadius.TopLeft, CornerRadius.TopLeft);
            return arranged;
        }
    }

    internal sealed class HoverPicture : Image
    {
        internal HoverPicture(ImageSource picture)
        {
            Source = picture;
            Height = PreviewWidth * .62;
        }

        protected override Size MeasureOverride(Size constraint) => new(Math.Min(PreviewWidth, constraint.Width), Height);

        protected override Size ArrangeOverride(Size size) => size;

        protected override void OnRender(DrawingContext drawing)
        {
            var picture = Source;
            var size = RenderSize;
            var scale = Math.Max(size.Width / picture.Width, size.Height / picture.Height);
            var width = picture.Width * scale;
            drawing.PushClip(new RectangleGeometry(new Rect(size)));
            drawing.DrawImage(picture, new Rect((size.Width - width) / 2, 0, width, picture.Height * scale));
            drawing.Pop();
        }
    }

    private bool PreviewAsleep(Tab tab) => tab.PutDown || web.GetValueOrDefault(tab.Id)?.Core is not { IsSuspended: false };

    internal Border PreviewCard(Tab tab)
    {
        var body = new StackPanel();
        // WebView2 can wait for another frame when hidden. The saved frame was taken while the page was visible.
        if (!tab.Private && web.GetValueOrDefault(tab.Id)?.PreviewImage is { } picture)
            body.Children.Add(new HoverPicture(picture));
        var asleep = PreviewAsleep(tab);
        Uri.TryCreate(tab.Url, UriKind.Absolute, out var address);
        var host = address?.Host ?? "";
        var site = address is null ? "" : host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] :
            host.Length > 0 ? host : address.IsFile ? "File" : address.Scheme;
        var title = Design.Text(string.IsNullOrEmpty(tab.Title) ? tab.Label : tab.Title, "Ink", 12);
        title.TextWrapping = TextWrapping.Wrap;
        title.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
        title.LineHeight = 16;
        title.MaxHeight = 32;
        title.FontWeight = FontWeights.Medium;
        title.Margin = new Thickness(11, 9, 11, 3);
        body.Children.Add(title);
        var count = asleep ? null : Unread.Glance(tab.Title, host);
        var detail = new Grid { Margin = new Thickness(11, 0, 11, 9), HorizontalAlignment = HorizontalAlignment.Left };
        detail.ColumnDefinitions.Add(new ColumnDefinition());
        detail.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        detail.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        if (site.Length > 0) detail.Children.Add(Design.Text(site, "Muted", 11));
        if (asleep || count is not null)
        {
            if (site.Length > 0)
            {
                var separator = Design.Text("·", "Muted", 11);
                separator.Margin = new Thickness(6, 0, 6, 0);
                Grid.SetColumn(separator, 1);
                detail.Children.Add(separator);
            }
            var status = asleep ? Design.Text("Asleep", "Muted", 11) : Design.Text(count + " unread", "Ink", 11);
            Grid.SetColumn(status, 2);
            detail.Children.Add(status);
        }
        body.Children.Add(detail);
        var card = CardBorder(body);
        card.Width = PreviewWidth + 2;
        return card;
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
        var canvas = new Canvas { Width = icon.Width, Height = icon.Height };
        canvas.Children.Add(icon);
        canvas.Children.Add(mark);
        Canvas.SetLeft(mark, icon.Width + 2 - mark.DesiredSize.Width / 2);
        Canvas.SetTop(mark, -7);
        return new Border { Child = canvas, Width = icon.Width, Height = icon.Height };
    }
}
