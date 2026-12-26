using System.Runtime.InteropServices;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal sealed class FindIndicator(Canvas layer, Preferences prefs)
{
    private CancellationTokenSource? showing;
    private Border? bubble;

    internal static bool Animates(Preferences prefs) => !prefs.InstantMotion && SystemParameters.ClientAreaAnimation;

    internal void Dismiss()
    {
        showing?.Cancel();
        showing = null;
        if (bubble != null) layer.Children.Remove(bubble);
        bubble = null;
    }

    internal async Task Show(WebView2CompositionControl view, PageFind.Indicator target)
    {
        Dismiss();
        using var display = new CancellationTokenSource();
        showing = display;
        void CancelDisplay()
        {
            if (showing == display) Dismiss();
        }
        void OnInput(object? sender, RoutedEventArgs args) => CancelDisplay();
        void OnVisibility(object sender, DependencyPropertyChangedEventArgs args) => CancelDisplay();
        void OnZoom(object? sender, EventArgs args) => CancelDisplay();
        void OnKey(object sender, KeyEventArgs args)
        {
            if (args.Key is Key.Space or Key.Home or Key.End or Key.PageUp or Key.PageDown or
                Key.Left or Key.Up or Key.Right or Key.Down) CancelDisplay();
        }
        MouseWheelEventHandler wheel = OnInput;
        MouseButtonEventHandler mouse = OnInput;
        KeyEventHandler key = OnKey;
        view.AddHandler(UIElement.PreviewMouseWheelEvent, wheel, handledEventsToo: true);
        view.AddHandler(UIElement.PreviewMouseDownEvent, mouse, handledEventsToo: true);
        view.AddHandler(UIElement.PreviewKeyDownEvent, key, handledEventsToo: true);
        view.PreviewTouchDown += OnInput;
        view.SizeChanged += OnInput;
        view.Unloaded += OnInput;
        view.IsVisibleChanged += OnVisibility;
        view.ZoomFactorChanged += OnZoom;
        try
        {
            var motion = Animates(prefs);
            if (target.Gliding && motion) await Task.Delay(267, display.Token);
            if (display.IsCancellationRequested || !view.IsVisible || !layer.IsVisible ||
                view.CoreWebView2 is not { } core) return;
            var scale = target.Scale * view.ZoomFactor;
            var rect = new Rect((target.X - target.OffsetX) * scale, (target.Y - target.OffsetY) * scale,
                target.Width * scale, target.Height * scale);
            var viewport = new Rect(view.RenderSize);
            if (!rect.IntersectsWith(viewport)) return;
            rect.Inflate(3, 2);
            rect.Intersect(viewport);
            if (rect.Width <= 0 || rect.Height <= 0) return;

            // WebView2's WPF image is backed by D3D. Freeze a crop of the
            // composition frame so the callout keeps the match it appeared over.
            BitmapFrame frame;
            using (var png = new MemoryStream())
            {
                await core.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, png);
                if (display.IsCancellationRequested || view.CoreWebView2 != core || !view.IsVisible || !layer.IsVisible)
                    return;
                png.Position = 0;
                frame = BitmapFrame.Create(png, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
            }
            var xScale = frame.PixelWidth / viewport.Width;
            var yScale = frame.PixelHeight / viewport.Height;
            var left = (int)Math.Floor(rect.Left * xScale);
            var top = (int)Math.Floor(rect.Top * yScale);
            var right = Math.Min(frame.PixelWidth, (int)Math.Ceiling(rect.Right * xScale));
            var bottom = Math.Min(frame.PixelHeight, (int)Math.Ceiling(rect.Bottom * yScale));
            if (left >= right || top >= bottom) return;
            var crop = new CroppedBitmap(frame, new Int32Rect(left, top, right - left, bottom - top));
            var image = new WriteableBitmap(crop);
            image.Freeze();
            rect = new Rect(left / xScale, top / yScale, image.PixelWidth / xScale, image.PixelHeight / yScale);
            var point = view.TranslatePoint(rect.TopLeft, layer);

            var highContrast = SystemParameters.HighContrast;
            bubble = new Border
            {
                Width = rect.Width + 6, Height = rect.Height + 4, CornerRadius = new CornerRadius(5),
                Padding = new Thickness(3, 2, 3, 2), IsHitTestVisible = false,
                Background = highContrast ? SystemColors.HighlightBrush : new SolidColorBrush(Color.FromRgb(255, 217, 56)),
                Child = new Border { Background = new ImageBrush(image), CornerRadius = new CornerRadius(3) },
                Effect = highContrast ? null : new DropShadowEffect { BlurRadius = 6, Direction = 270, ShadowDepth = 1, Opacity = .28 },
                RenderTransformOrigin = new Point(.5, .5)
            };
            Canvas.SetLeft(bubble, point.X - 3);
            Canvas.SetTop(bubble, point.Y - 2);
            layer.Children.Insert(0, bubble);
            if (motion)
            {
                var bounce = new DoubleAnimationUsingKeyFrames();
                bounce.KeyFrames.Add(new SplineDoubleKeyFrame(1.15, TimeSpan.FromMilliseconds(90), new KeySpline(0, 0, .58, 1)));
                bounce.KeyFrames.Add(new SplineDoubleKeyFrame(1, TimeSpan.FromMilliseconds(200), new KeySpline(.42, 0, .58, 1)));
                var transform = new ScaleTransform();
                bubble.RenderTransform = transform;
                transform.BeginAnimation(ScaleTransform.ScaleXProperty, bounce);
                transform.BeginAnimation(ScaleTransform.ScaleYProperty, bounce);
            }

            await Task.Delay(800, display.Token);
            if (display.IsCancellationRequested || bubble == null || !motion) return;
            bubble.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(150)));
            await Task.Delay(150, display.Token);
        }
        catch (OperationCanceledException) when (display.IsCancellationRequested) { }
        catch (Exception error) when (error is COMException or InvalidOperationException or ArgumentException or
            IOException or NotSupportedException)
        {
            // The renderer can go away while its frame is in flight.
        }
        finally
        {
            view.RemoveHandler(UIElement.PreviewMouseWheelEvent, wheel);
            view.RemoveHandler(UIElement.PreviewMouseDownEvent, mouse);
            view.RemoveHandler(UIElement.PreviewKeyDownEvent, key);
            view.PreviewTouchDown -= OnInput;
            view.SizeChanged -= OnInput;
            view.Unloaded -= OnInput;
            view.IsVisibleChanged -= OnVisibility;
            view.ZoomFactorChanged -= OnZoom;
            if (showing == display) Dismiss();
        }
    }
}
