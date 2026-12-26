using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static void ExerciseRestingLights()
    {
        var owner = new Window();
        foreach (var vertical in new[] { false, true })
        foreach (var dark in new[] { false, true })
        {
            var group = new TrafficLights(owner, vertical, dark);
            var red = group.Add(LightKind.Close, "Close", () => { });
            var amber = group.Add(LightKind.Minimize, "Minimize", () => { });
            var green = group.Add(LightKind.Zoom, "Maximize", () => { });
            var size = vertical ? new Size(23, 69) : new Size(69, 23);
            group.Measure(size);
            group.Arrange(new Rect(size));
            group.UpdateLayout();
            Check(group.RenderSize == size && red.RenderSize == new Size(18, 18),
                "Each 14-point face has two points of extra target on each side.");
            Point At(double along, double across = 11.5) => vertical ? new(across, along) : new(along, across);
            foreach (var p in new[] { At(11.5), At(23), At(57.5), At(2.5), At(66.49) })
            {
                group.TrackPointer(p);
                Check(group.Revealed && group.Colored, "Hover includes the gaps and the two-point halo.");
                group.TrackPointer(null);
                Check(!group.Revealed && !group.Colored, "An inactive window clears all signs on exit.");
            }
            foreach (var p in new[] { At(2.49), At(66.5), At(23, 2), At(23, 21), At(120) })
            {
                group.TrackPointer(p);
                Check(!group.Revealed, "The title drag area leaves the inactive circles alone.");
            }
            if (SystemParameters.HighContrast) continue;
            foreach (var scale in new[] { 1d, 1.5, 2 })
            {
                var idle = Sample(red, scale);
                Check(idle.R == idle.G && idle.G == idle.B && idle.R == (dark ? 77 : 204),
                    "The inactive lights are solid neutral circles in both themes.");
                group.SetSnapHover(true);
                var r = Sample(red, scale);
                var a = Sample(amber, scale);
                var g = Sample(green, scale);
                Check(r.R > r.G && a.R > a.B && a.G > a.B && g.G > g.R && g.G > g.B,
                    $"Windows Snap reveals close, minimize and zoom at {scale}x. Got {r}, {a}, {g}.");
                Check(Sample(amber, scale, 4).B > Sample(amber, scale, -3).B &&
                    Sample(amber, scale, -3).G > a.G, "The lower reflection and hover minus are visible.");
                amber.IsEnabled = false;
                Check(Sample(amber, scale) == idle, "The disabled full-screen minimize light stays neutral.");
                amber.IsEnabled = true;
                group.SetSnapHover(false);
                Check(Sample(red, scale) == idle, "Leaving Snap restores the resting palette.");
            }
        }
        owner.Close();

        static Color Sample(TrafficLightButton light, double scale, int offset = 0)
        {
            var group = (TrafficLights)light.Parent;
            group.Measure(group.RenderSize);
            group.Arrange(new Rect(group.RenderSize));
            group.UpdateLayout();
            var image = new RenderTargetBitmap((int)Math.Ceiling(group.ActualWidth * scale),
                (int)Math.Ceiling(group.ActualHeight * scale), 96 * scale, 96 * scale, PixelFormats.Pbgra32);
            image.Render(group);
            var point = light.TranslatePoint(new Point(9, 9 + offset), group);
            byte[] pixel = new byte[4];
            image.CopyPixels(new Int32Rect((int)(point.X * scale), (int)(point.Y * scale), 1, 1), pixel, 4, 0);
            return Color.FromArgb(pixel[3], pixel[2], pixel[1], pixel[0]);
        }
    }
}
