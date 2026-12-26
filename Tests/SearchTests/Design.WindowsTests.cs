using System.Windows.Automation;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static void CheckCapsuleRendering()
    {
        CheckCapsulePixels();
        foreach (var scale in new[] { 1, 1.25, 1.5, 2 })
        foreach (var look in new[] { Look.Dark, Look.Light })
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, UseLayoutRounding = true };
            VisualTreeHelper.SetRootDpi(row, new DpiScale(scale, scale));
            Design.Apply(row, look);
            foreach (var name in new[] { "Select", "Sign out of everything", "Done" })
                row.Children.Add(Design.ActionPill(name, name, () => { }, filled: name == "Done"));
            row.Measure(new Size(450, double.PositiveInfinity));
            row.Arrange(new Rect(row.DesiredSize));
            row.UpdateLayout();
            foreach (Button button in row.Children) CheckActionPill(button);
        }
    }

    private static void CheckActionPill(Button button)
    {
        var surface = (Border)button.Template.FindName("Surface", button);
        var edge = (Border)button.Template.FindName("Edge", button);
        var radius = Math.Min(button.ActualWidth, button.ActualHeight) / 2;
        Check(radius > 0 && surface.RenderSize == button.RenderSize && edge.RenderSize == surface.RenderSize &&
            HasCircularEnds(surface, radius) && edge.BorderThickness == new Thickness(1) &&
            HasCircularEnds(edge, radius - .5) && button.Padding == new Thickness(10, 5, 10, 5),
            AutomationProperties.GetName(button) + " has semicircular ends with an inset outline that follows the fill.");
    }

    private static bool HasCircularEnds(Border border, double radius) =>
        VisualTreeHelper.GetDrawing(border)?.Children.OfType<GeometryDrawing>().Any(item =>
            item.Geometry is RectangleGeometry path && path.RadiusX == radius && path.RadiusY == radius) == true;

    private static void CheckCapsulePixels()
    {
        // Use the same border at several sizes, including a very short download fill.
        // Sampling both sides of the arc catches stretched ovals and square ends.
        var shape = new CapsuleBorder { Background = Brushes.White };
        foreach (var size in new[] { new Size(46, 24), new Size(120, 27), new Size(2, 3), new Size(34, 3) })
        {
            shape.Measure(size);
            shape.Arrange(new Rect(size));
            var scale = size.Height < 4 ? 32 : 4;
            var bitmap = new RenderTargetBitmap((int)size.Width * scale, (int)size.Height * scale,
                96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(shape);
            var pixel = new byte[4];
            byte Alpha(int x, int y)
            {
                bitmap.CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
                return pixel[3];
            }
            var radius = Math.Min(bitmap.PixelWidth, bitmap.PixelHeight) / 2;
            var inside = (int)(radius * .35);
            var outside = (int)(radius * .18);
            Check(Alpha(inside, inside) > 220 && Alpha(outside, outside) < 30 &&
                Alpha(bitmap.PixelWidth - inside - 1, bitmap.PixelHeight - inside - 1) > 220 &&
                Alpha(bitmap.PixelWidth - outside - 1, bitmap.PixelHeight - outside - 1) < 30,
                $"The {size} capsule keeps circular ends after layout.");
        }
    }
}
