using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("pins.colours"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool PinColours { get; set; }
}

// The icon is rasterized into premultiplied BGRA, top row first, by the
// desktop adapter. All measurements and gradient work use only that copy.
public static class IconBackdrop
{
    private const double LightGround = .86, DarkGround = .035;
    public const int BorderSize = 128;
    public enum Plate { Light, Dark }
    public readonly record struct Shade(double Mean, double LightShare, double DarkShare, double Cover);

    private static double Contrast(double a, double b) => (Math.Max(a, b) + .05) / (Math.Min(a, b) + .05);
    private static double Channel(byte value, byte alpha) => Math.Min(1, (double)value / alpha);

    public static Plate? Kind(Shade? shade, bool dark)
    {
        if (shade is not { Cover: < .8 } s || Contrast(s.Mean, dark ? DarkGround : LightGround) >= 1.9 ||
            (dark ? s.LightShare : s.DarkShare) >= .03) return null;
        return dark ? Plate.Light : Plate.Dark;
    }

    public static Shade? Measure(ReadOnlySpan<byte> pixels)
    {
        if (pixels.Length == 0 || pixels.Length % 4 != 0) return null;
        double total = 0, weight = 0, light = 0, dark = 0;
        var opaque = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            var a = pixels[i + 3];
            if (a <= 127) continue;
            opaque++;
            var r = Channel(pixels[i + 2], a);
            var g = Channel(pixels[i + 1], a);
            var b = Channel(pixels[i], a);
            var luminance = PageTint.Luminance(r, g, b);
            var vivid = Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b)) >= .3;
            var threshold = vivid ? 1.3 : 2;
            total += luminance * a;
            weight += a;
            if (Contrast(luminance, DarkGround) >= threshold) light += a;
            if (Contrast(luminance, LightGround) >= threshold) dark += a;
        }
        return weight == 0 ? null : new(total / weight, light / weight, dark / weight, opaque * 4d / pixels.Length);
    }

    private readonly record struct Sample(double X, double Y, OKLab Colour, double Alpha);
    private static OKLab Blend(OKLab left, OKLab right, double t) => new(
        left.L * (1 - t) + right.L * t, left.A * (1 - t) + right.A * t, left.B * (1 - t) + right.B * t);

    public static byte[]? MeshGradient(ReadOnlySpan<byte> pixels, int width, int height)
    {
        if (width is <= 0 or > 64 || height is <= 0 or > 64 || pixels.Length != width * height * 4) return null;
        var samples = new List<Sample>();
        int left = width, right = 0, top = height, bottom = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            var a = pixels[i + 3];
            if (a < 26) continue;
            var x = i / 4 % width;
            var y = i / 4 / width;
            left = Math.Min(left, x);
            right = Math.Max(right, x);
            top = Math.Min(top, y);
            bottom = Math.Max(bottom, y);
            var lab = OKLab.FromSrgb(Channel(pixels[i + 2], a), Channel(pixels[i + 1], a), Channel(pixels[i], a));
            samples.Add(new(x, y, lab, a / 255d));
        }
        if (samples.Count == 0) return null;

        // Crop transparent margins before calculating a 5 × 5 OKLab field.
        // Samples near each point get a Gaussian weight, scaled by opacity.
        const int cells = 4;
        const double sigma = .19;
        var mesh = new OKLab[cells + 1, cells + 1];
        for (var j = 0; j <= cells; j++)
        for (var i = 0; i <= cells; i++)
        {
            double l = 0, a = 0, b = 0, sum = 0;
            foreach (var sample in samples)
            {
                var dx = (sample.X - left + .5) / (right - left + 1) - (double)i / cells;
                var dy = (sample.Y - top + .5) / (bottom - top + 1) - (double)j / cells;
                var w = sample.Alpha * Math.Exp(-(dx * dx + dy * dy) / (2 * sigma * sigma));
                l += w * sample.Colour.L;
                a += w * sample.Colour.A;
                b += w * sample.Colour.B;
                sum += w;
            }
            mesh[i, j] = new(l / sum, a / sum, b / sum);
        }

        // The mesh extends 30% beyond each edge. Interpolate the part the
        // live square shows in OKLab, then convert the result back to sRGB.
        static double Coordinate(int pixel) => ((pixel + .5) / BorderSize + .3) / 1.6 * cells;
        var picture = new byte[BorderSize * BorderSize * 4];
        for (var y = 0; y < BorderSize; y++)
        for (var x = 0; x < BorderSize; x++)
        {
            var u = Coordinate(x);
            var v = Coordinate(y);
            var i = (int)u;
            var j = (int)v;
            var above = Blend(mesh[i, j], mesh[i + 1, j], u - i);
            var below = Blend(mesh[i, j + 1], mesh[i + 1, j + 1], u - i);
            var (red, green, blue) = Blend(above, below, v - j).Srgb();
            var index = (y * BorderSize + x) * 4;
            picture[index] = blue;
            picture[index + 1] = green;
            picture[index + 2] = red;
            picture[index + 3] = 255;
        }
        return picture;
    }
}
