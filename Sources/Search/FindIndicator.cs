using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal sealed class FindIndicator(Canvas layer, Preferences prefs)
{
    private CancellationTokenSource? showing;
    private Border? bubble;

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
        void OnInput(object? sender, RoutedEventArgs args) => Dismiss();
        void OnKey(object sender, KeyEventArgs args)
        {
            if (args.Key is Key.Space or Key.Home or Key.End or Key.PageUp or Key.PageDown or
                Key.Left or Key.Up or Key.Right or Key.Down) Dismiss();
        }
        view.PreviewMouseWheel += OnInput;
        view.PreviewMouseDown += OnInput;
        view.PreviewTouchDown += OnInput;
        view.SizeChanged += OnInput;
        view.Unloaded += OnInput;
        view.PreviewKeyDown += OnKey;
        try
        {
            var motion = !prefs.InstantMotion && SystemParameters.ClientAreaAnimation;
            if (target.Gliding && motion) await Task.Delay(267, display.Token);
            if (!view.IsVisible || !layer.IsVisible || display.IsCancellationRequested) return;
            var scale = target.Scale * view.ZoomFactor;
            var rect = new Rect((target.X - target.OffsetX) * scale, (target.Y - target.OffsetY) * scale,
                target.Width * scale, target.Height * scale);
            var viewport = new Rect(view.RenderSize);
            if (!rect.IntersectsWith(viewport)) return;
            rect.Inflate(3, 2);
            rect.Intersect(viewport);
            var point = view.TranslatePoint(rect.TopLeft, layer);

            // The composition control is already a WPF visual. Sample only the marked area,
            // without a second full-page capture, writing a file or modifying page content.
            var picture = new VisualBrush(view) { ViewboxUnits = BrushMappingMode.Absolute, Viewbox = rect };
            bubble = new Border
            {
                Width = rect.Width + 6, Height = rect.Height + 4, CornerRadius = new CornerRadius(5),
                Padding = new Thickness(3, 2, 3, 2), IsHitTestVisible = false,
                Background = new SolidColorBrush(Color.FromRgb(255, 217, 56)),
                Child = new Border { Background = picture, CornerRadius = new CornerRadius(3) },
                Effect = new DropShadowEffect { BlurRadius = 6, ShadowDepth = 1, Opacity = .28 },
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
        finally
        {
            view.PreviewMouseWheel -= OnInput;
            view.PreviewMouseDown -= OnInput;
            view.PreviewTouchDown -= OnInput;
            view.SizeChanged -= OnInput;
            view.Unloaded -= OnInput;
            view.PreviewKeyDown -= OnKey;
            if (showing == display) Dismiss();
        }
    }
}
