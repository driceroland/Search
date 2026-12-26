using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static void ExerciseCardEdge()
    {
        const int width = 120, height = 100, gap = 8;
        var viewport = new Border { Background = Brushes.White };
        var toolbar = new Border { Background = Brushes.LightGray, Height = 20 };
        var content = new DockPanel();
        DockPanel.SetDock(toolbar, Dock.Top);
        content.Children.Add(toolbar);
        content.Children.Add(viewport);
        var card = new CardEdge
        {
            Child = content, Background = Brushes.White, BorderBrush = Brushes.Black,
            Margin = new Thickness(gap)
        };
        var frame = new Grid { Background = Brushes.White, Children = { card } };

        BitmapSource Render(double scale = 1)
        {
            VisualTreeHelper.SetRootDpi(frame, new DpiScale(scale, scale));
            // This detached visual has no monitor to trigger a DPI layout pass.
            card.InvalidateArrange();
            frame.Measure(new Size(width, height));
            frame.Arrange(new Rect(0, 0, width, height));
            frame.UpdateLayout();
            var image = new RenderTargetBitmap((int)(width * scale), (int)(height * scale),
                96 * scale, 96 * scale, PixelFormats.Pbgra32);
            image.Render(frame);
            return image;
        }

        static byte Red(BitmapSource image, int x, int y)
        {
            var pixel = new byte[4];
            image.CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
            return pixel[2];
        }

        card.SetCard(10);
        foreach (var scale in new[] { 1d, 1.5d })
        {
            var crisp = Render(scale);
            var x = (int)(width / 2 * scale);
            var y = (int)((height - gap) * scale);
            Check(Red(crisp, x, y - 2) == 255 && Red(crisp, x, y - 1) is >= 233 and <= 236 && Red(crisp, x, y) == 255,
                "The crisp outline occupies one physical pixel, with no shadow outside it.");
        }
        Check(ReferenceEquals(card.Child, content) && content.Clip is { } clip &&
            !clip.FillContains(new Point(1, 1)) && clip.FillContains(new Point(1, toolbar.Height + 1)) &&
            viewport.ActualWidth == card.ActualWidth && viewport.ActualHeight == card.ActualHeight - toolbar.Height,
            "The toolbar shares the outer clip and the edge leaves the page viewport at its full size.");
        Check(ReferenceEquals(VisualTreeHelper.HitTest(frame, new Point(gap + 40, gap + .25))?.VisualHit, toolbar),
            "The edge overlay passes mouse hits through to the toolbar.");

        card.SetCard(10, softShadow: true);
        var soft = Render();
        Check(Red(soft, width / 2, height - gap + 1) < Red(soft, width / 2, gap - 2) &&
            Red(soft, width / 2, height - 1) == 255 && card.Effect is null && content.Effect is null,
            "The soft shadow falls below the card and the content needs no WPF effect.");

        content.Children.Remove(toolbar);
        card.Margin = new Thickness(gap, gap, 0, gap);
        Render();
        Check(content.Clip is { } pageOutline && !pageOutline.FillContains(new Point(1, 1)) &&
            viewport.ActualHeight == card.ActualHeight && card.TranslatePoint(new Point(), frame).X == gap,
            "With a right-hand sidebar and no toolbar, the page itself takes the rounded top corners.");

        card.Background = Brushes.Transparent;
        var home = Render();
        Check(!card.HasCard && content.Clip is null && Red(home, width / 2, height - gap + 1) == 255,
            "Home behind the chrome removes the ground, edge, shadow and clip.");

        card.Background = Brushes.White;
        card.SetCard(0);
        card.Margin = new Thickness(0);
        var flush = Render();
        Check(!card.HasCard && content.Clip is null && viewport.ActualWidth == width && Red(flush, width / 2, height - 1) == 255,
            "The flush card fills the window with square corners and no edge decoration.");
    }
}
