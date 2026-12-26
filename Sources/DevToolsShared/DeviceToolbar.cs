namespace Search.Core;

public sealed record LiteDevice(string Name, int Width, int Height, double PixelRatio, string UserAgent)
{
    private const string IPhone = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";
    private const string IPad = "Mozilla/5.0 (iPad; CPU OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";
    private static string Android(string model) =>
        $"Mozilla/5.0 (Linux; Android 14; {model}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36";

    // Viewport presets match the pinned Swift Device Toolbar.
    public static IReadOnlyList<LiteDevice> Presets { get; } = Array.AsReadOnly(new LiteDevice[]
    {
        new("iPhone SE", 375, 667, 2, IPhone),
        new("iPhone 16", 393, 852, 3, IPhone),
        new("iPhone 16 Pro Max", 440, 956, 3, IPhone),
        new("Pixel 9", 412, 924, 2.625, Android("Pixel 9")),
        new("Samsung Galaxy A55", 360, 800, 2.25, Android("SM-A556B")),
        new("Moto G Power", 412, 823, 1.75, Android("moto g power (2022)")),
        new("iPad Mini", 768, 1024, 2, IPad),
        new("iPad Air", 820, 1180, 2, IPad)
    });
}

public enum LiteColorScheme { Default, Light, Dark }
public enum LiteVision { Default, Blurred, Protanopia, Deuteranopia, Tritanopia, Achromatopsia }

public sealed record LiteLocation(string Name, double? Latitude, double? Longitude)
{
    public static IReadOnlyList<LiteLocation> Presets { get; } = Array.AsReadOnly(new LiteLocation[]
    {
        new("Unavailable", null, null),
        new("Berlin", 52.520007, 13.404954),
        new("London", 51.507351, -0.127758),
        new("Mumbai", 19.075984, 72.877656),
        new("San Francisco", 37.774929, -122.419416),
        new("Shanghai", 31.230416, 121.473701),
        new("São Paulo", -23.55052, -46.633309),
        new("Tokyo", 35.689487, 139.691706)
    });
}

public sealed record LiteOrientation(string Name, double Alpha, double Beta, double Gamma)
{
    public static IReadOnlyList<LiteOrientation> Presets { get; } = Array.AsReadOnly(new LiteOrientation[]
    {
        new("Portrait", 0, 90, 0),
        new("Portrait upside down", 180, -90, 0),
        new("Landscape left", 90, 0, -90),
        new("Landscape right", 270, 0, 90),
        new("Display up", 0, 0, 0),
        new("Display down", 0, 180, 0)
    });
}

public sealed record LiteEmulation(
    LiteDevice? Device = null, int Width = 390, int Height = 844, double PixelRatio = 1,
    bool Landscape = false, bool MobileTouch = true, LiteColorScheme ColorScheme = LiteColorScheme.Default,
    bool ReducedMotion = false, bool AutoDark = false, bool NoLocalFonts = false, LiteVision Vision = LiteVision.Default,
    LiteLocation? Location = null, LiteOrientation? Orientation = null)
{
    public static int ClampSize(int value) => Math.Clamp(value, 50, 4096);

    public (int Width, int Height) Viewport
    {
        get
        {
            var width = ClampSize(Device?.Width ?? Width);
            var height = ClampSize(Device?.Height ?? Height);
            return Landscape ? (height, width) : (width, height);
        }
    }

    public double EffectivePixelRatio
    {
        get
        {
            var value = Device?.PixelRatio ?? PixelRatio;
            return double.IsFinite(value) ? Math.Clamp(value, 1, 4) : 1;
        }
    }

    public double Fit(double availableWidth, double availableHeight)
    {
        var (width, height) = Viewport;
        if (!double.IsFinite(availableWidth) || !double.IsFinite(availableHeight) ||
            availableWidth <= 0 || availableHeight <= 0) return 1;
        return Math.Min(1, Math.Min(availableWidth / width, availableHeight / height));
    }
}
