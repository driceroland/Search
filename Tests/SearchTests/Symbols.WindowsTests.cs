using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static void ExerciseSymbols()
    {
        string[] names =
        [
            "sidebar.left", "sidebar.right", "chevron.left", "chevron.right", "chevron.down",
            "arrow.clockwise", "xmark", "plus", "folder", "gearshape", "bookmark", "book",
            "arrow.down.circle", "puzzlepiece.extension", "person.crop.circle", "circle", "clock"
        ];
        var host = new Grid();
        Design.Apply(host, Look.Light);
        foreach (var name in names)
        {
            var icon = Symbols.Draw(name);
            host.Children.Add(icon);
            Arrange(host, 12);
            Check(icon is not TextBlock && icon.RenderSize == new Size(12, 12), $"{name} uses the vector icon box.");
            foreach (var scale in new[] { 1d, 1.5, 2 })
            {
                var pixels = Raster(icon, scale);
                Check(pixels.Where((_, index) => index % 4 == 3).Any(alpha => alpha > 0),
                    $"{name} renders at {scale:P0} DPI scaling.");
            }
            host.Children.Clear();
        }

        var back = Symbols.Draw("chevron.left", "Ink", 15);
        var button = Design.Button(back, "Back", () => { });
        host.Children.Add(button);
        Arrange(host, 40);
        Check(back.RenderSize == new Size(15, 15) && !back.Focusable &&
            ReferenceEquals(VisualTreeHelper.HitTest(back, new Point(.5, .5))?.VisualHit, back),
            "The icon retains its requested size and the normal content hit area.");

        var light = Raster(back, 2);
        Design.Apply(host, Look.Dark);
        Arrange(host, 40);
        if (!SystemParameters.HighContrast)
            Check(!light.SequenceEqual(Raster(back, 2)), "Changing the palette recolours the same icon.");
        host.Resources["Ink"] = Brushes.Red;
        Arrange(host, 40);
        var red = Raster(back, 2);
        Check(red.Where((_, index) => index % 4 == 2).Any(channel => channel > 0) &&
            red.Where((_, index) => index % 4 == 0).All(channel => channel == 0),
            "The caller's brush key resolves to the current resource.");

        button.IsEnabled = false;
        Arrange(host, 40);
        Check(button.Template.FindName("Surface", button) is Border { Opacity: .45 } && back.Opacity == 1,
            "The standard button template dims the icon once.");
        Check(Symbols.Draw("\uE7F4", "Ink", 13) is TextBlock { Text: "\uE7F4", FontSize: 13 } fallback &&
            ReferenceEquals(fallback.FontFamily, Design.Symbols), "Unmapped glyphs use the existing icon font.");

        static void Arrange(FrameworkElement element, double size)
        {
            element.Measure(new Size(size, size));
            element.Arrange(new Rect(0, 0, size, size));
            element.UpdateLayout();
        }

        static byte[] Raster(FrameworkElement icon, double scale)
        {
            var width = (int)Math.Ceiling(icon.ActualWidth * scale);
            var height = (int)Math.Ceiling(icon.ActualHeight * scale);
            var bitmap = new RenderTargetBitmap(width, height, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(icon);
            var pixels = new byte[width * height * 4];
            bitmap.CopyPixels(pixels, width * 4, 0);
            return pixels;
        }
    }
}
