using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static class IconRaster
{
    // Each decoded image owns its measurements. Replacing the icon starts a
    // fresh entry and lets the old picture and cache be collected together.
    private sealed class Entry
    {
        internal bool Measured;
        internal IconBackdrop.Shade? Shade;
        internal Task<BitmapSource?>? Border;
    }

    private static readonly ConditionalWeakTable<BitmapSource, Entry> Cache = new();
    internal static int Measured { get; private set; }
    internal static int BordersMade { get; private set; }

    internal static byte[] Pixels(BitmapSource image, int width, int height)
    {
        var scaled = new TransformedBitmap(image, new ScaleTransform((double)width / image.PixelWidth,
            (double)height / image.PixelHeight));
        var bitmap = new FormatConvertedBitmap(scaled, PixelFormats.Pbgra32, null, 0);
        var pixels = new byte[bitmap.PixelWidth * bitmap.PixelHeight * 4];
        bitmap.CopyPixels(pixels, bitmap.PixelWidth * 4, 0);
        return pixels;
    }

    private static bool BitmapError(Exception error) => error is InvalidOperationException or ArgumentException or
        COMException or NotSupportedException or FormatException or IOException;

    internal static IconBackdrop.Plate? Plate(BitmapSource icon, bool dark)
    {
        var entry = Cache.GetOrCreateValue(icon);
        if (!entry.Measured)
        {
            entry.Measured = true;
            Measured++;
            try { entry.Shade = IconBackdrop.Measure(Pixels(icon, 32, 32)); }
            catch (Exception error) when (BitmapError(error)) { entry.Shade = null; }
        }
        return IconBackdrop.Kind(entry.Shade, dark);
    }

    internal static Task<BitmapSource?> Border(BitmapSource icon) => Cache.GetOrCreateValue(icon).Border ??= MakeBorder(icon);

    private static async Task<BitmapSource?> MakeBorder(BitmapSource icon)
    {
        BordersMade++;
        try
        {
            var fit = 64d / Math.Max(icon.PixelWidth, icon.PixelHeight);
            var width = Math.Max(1, (int)Math.Round(fit * icon.PixelWidth, MidpointRounding.AwayFromZero));
            var height = Math.Max(1, (int)Math.Round(fit * icon.PixelHeight, MidpointRounding.AwayFromZero));
            var pixels = Pixels(icon, width, height);
            var field = await Task.Run(() => IconBackdrop.MeshGradient(pixels, width, height));
            if (field == null) return null;
            const int size = IconBackdrop.BorderSize;
            var bitmap = BitmapSource.Create(size, size, 96, 96, PixelFormats.Pbgra32, null, field, size * 4);
            bitmap.Freeze();
            return bitmap;
        }
        catch (Exception error) when (BitmapError(error)) { return null; }
    }

    internal static void AddPlate(Border badge, bool dark)
    {
        if (badge.Child is not Image { Source: BitmapSource image } mark || Plate(image, dark) is not { } kind) return;
        var size = mark.Width;
        var plate = new Border
        {
            Background = kind == IconBackdrop.Plate.Light ? new SolidColorBrush(Color.FromArgb(235, 255, 255, 255))
                : new SolidColorBrush(Color.FromArgb(184, 0, 0, 0)),
            CornerRadius = new CornerRadius(.32 * size), Margin = new Thickness(-.14 * size),
            IsHitTestVisible = false
        };
        badge.Child = null;
        badge.Child = new Grid { Width = size, Height = size, Children = { plate, mark } };
    }
}

internal sealed partial class BrowserWindow
{
    private static readonly Lazy<ControlTemplate> ColouredPin = new(() =>
        Design.ButtonTemplate(false, "PinColourHover", sidebar: true));

    private bool PinSquareColours => Prefs.PinColours && Prefs.ShowsPinSquares && !top && !icons && !OpeningIcons;

    private void ColourPin(Button button, Border badge)
    {
        Design.Use(button, Control.BackgroundProperty, "Ground");
        if (SystemParameters.HighContrast)
        {
            button.BorderBrush = SystemColors.HighlightBrush;
            return;
        }

        button.Template = ColouredPin.Value;
        var image = badge.Child switch
        {
            Image mark => mark.Source as BitmapSource,
            Grid plate => plate.Children.OfType<Image>().FirstOrDefault()?.Source as BitmapSource,
            _ => null
        };
        Brush? field = null;
        void SizeLayers()
        {
            var width = button.ActualWidth;
            var height = button.ActualHeight;
            var line = Math.Min(width, height) * 1.5 / 34;
            if (button.Template.FindName("Edge", button) is not Border edge || line == 0) return;
            edge.BorderThickness = new Thickness(line);
            if (field == null) return;

            // Thin the ground inside the rim on hover, using the same full-size field as the edge.
            var radius = Math.Max(0, edge.CornerRadius.TopLeft - line);
            var bounds = new RectangleGeometry(new Rect(0, 0, 1, 1));
            var wash = field is ImageBrush imageField ? new ImageBrush(imageField.ImageSource) { Stretch = Stretch.Fill } : field.Clone();
            wash.Opacity = field.Opacity * .15;
            var inside = new DrawingGroup
            {
                ClipGeometry = new RectangleGeometry(new Rect(line / width, line / height,
                    1 - 2 * line / width, 1 - 2 * line / height), radius / width, radius / height),
                Children = { new GeometryDrawing(wash, null, bounds) }
            };
            var drawing = new DrawingGroup
            {
                Children = { new GeometryDrawing(button.Background, null, bounds), inside }
            };
            button.Resources["PinColourHover"] = new DrawingBrush(drawing);
        }
        button.SizeChanged += (_, _) => SizeLayers();
        button.Loaded += async (_, _) =>
        {
            button.Resources["PinColourHover"] = button.Background;
            SizeLayers();
            if (image == null || button.IsVisible) await Paint();
        };
        button.IsVisibleChanged += async (_, _) =>
        {
            if (image != null && button.IsLoaded && button.IsVisible) await Paint();
        };

        async Task Paint()
        {
            if (field != null) return;
            var picture = image == null ? null : await IconRaster.Border(image);
            if (!button.IsLoaded || field != null) return;
            if (picture == null)
            {
                field = ((Brush)button.FindResource("Ink")).Clone();
                field.Opacity = .35;
            }
            else field = new ImageBrush(picture) { Stretch = Stretch.Fill, Opacity = .65 };
            button.BorderBrush = field;
            SizeLayers();
        }
    }
}
