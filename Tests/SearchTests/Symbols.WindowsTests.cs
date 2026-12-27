using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static void ExerciseSymbols()
    {
        string[] categories =
        [
            "sparkle", "gearshape", "paintbrush", "photo.artframe", "square.on.square", "globe",
            "square.stack", "key", "hand.raised", "puzzlepiece.extension", "keyboard", "info.circle"
        ];
        string[] controls =
        [
            "sidebar.left", "sidebar.right", "chevron.left", "chevron.right", "chevron.down", "chevron.up",
            "arrow.clockwise", "arrow.uturn.backward", "arrow.right", "xmark", "xmark.circle.fill", "plus", "minus",
            "magnifyingglass", "checkmark", "checkmark.circle", "folder", "bookmark", "book", "arrow.down.circle",
            "person.crop.circle", "circle", "clock", "rectangle.split.3x1", "doc", "link", "shield", "lock", "eye",
            "camera.viewfinder", "doc.on.clipboard", "arrow.up.and.down.and.arrow.left.and.right",
            "chevron.left.forwardslash.chevron.right", "command", "arrow.triangle.2.circlepath",
            "circle.grid.2x1", "questionmark.square.dashed", "rectangle.portrait", "text.alignleft",
            "speaker.wave.2.fill", "speaker.slash.fill", "speedometer", "text.line.first.and.arrowtriangle.forward"
        ];
        var host = new Grid();
        var categoryRasters = new HashSet<string>();
        Design.Apply(host, Look.Light);
        foreach (var name in categories.Concat(controls))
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
            if (categories.Contains(name))
                Check(categoryRasters.Add(Convert.ToHexString(Raster(icon, 2))), $"{name} has a distinct category shape.");
            host.Children.Clear();
        }

        (string Legacy, string Name)[] aliases =
        [
            ("\uE734", "sparkle"), ("\uE790", "paintbrush"), ("\uE91B", "photo.artframe"), ("\uECA5", "square.stack"),
            ("\uE192", "key"), ("\uE765", "keyboard"), ("\uE946", "info.circle"), ("\uE721", "magnifyingglass"),
            ("\uE738", "minus"), ("\uE711", "xmark"), ("\uE74F", "speaker.slash.fill"), ("\uE767", "speaker.wave.2.fill")
        ];
        foreach (var (legacy, name) in aliases)
        {
            var alias = Symbols.Draw(legacy, "Ink", 13);
            var named = Symbols.Draw(name, "Ink", 13);
            host.Children.Add(alias);
            host.Children.Add(named);
            Arrange(host, 13);
            Check(alias is not TextBlock && alias.RenderSize == new Size(13, 13) &&
                Raster(alias, 2).SequenceEqual(Raster(named, 2)), $"The legacy icon for {name} uses the same vector.");
            host.Children.Clear();
        }

        host.Resources["Ink"] = Brushes.Red;
        host.Resources["Muted"] = Brushes.Blue;
        var selected = Symbols.Draw("photo.artframe", "Ink", 13);
        var unselected = Symbols.Draw("photo.artframe", "Muted", 13);
        host.Children.Add(selected);
        host.Children.Add(unselected);
        Arrange(host, 13);
        var selectedPixels = Raster(selected, 2);
        var unselectedPixels = Raster(unselected, 2);
        Check(selectedPixels.Where((_, index) => index % 4 == 2).Any(channel => channel > 0) &&
            unselectedPixels.Where((_, index) => index % 4 == 0).Any(channel => channel > 0) &&
            selectedPixels.Where((_, index) => index % 4 == 3).SequenceEqual(unselectedPixels.Where((_, index) => index % 4 == 3)),
            "Selected and unselected category icons use their brushes with the same fill and outline.");
        host.Children.Clear();
        Design.Apply(host, Look.Light);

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
