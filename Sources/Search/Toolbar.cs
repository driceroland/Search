namespace Search.Core;

public static class Toolbar
{
    public static bool KeepsFoldDoor(Preferences prefs, bool folded) => prefs.ShowSidebarButton && folded;
    public static double RowHeight(Preferences prefs, bool fullScreen, bool folded, bool card) =>
        card ? 36 : fullScreen && folded && prefs.TintsAddress ? 34 : 52;
}

public static class PageTint
{
    public const double DarkGround = .11;

    internal static double Luminance(double red, double green, double blue)
    {
        static double Linear(double c) => c <= .04045 ? c / 12.92 : Math.Pow((c + .055) / 1.055, 2.4);
        return .2126 * Linear(red) + .7152 * Linear(green) + .0722 * Linear(blue);
    }

    // Pick the higher-contrast ink after compositing over the window ground.
    public static bool Dark(double red, double green, double blue, double alpha = 1, double ground = 1)
    {
        var a = Math.Clamp(alpha, 0, 1);
        double Over(double channel) => Math.Clamp(channel * a + ground * (1 - a), 0, 1);
        var l = Luminance(Over(red), Over(green), Over(blue));
        return (l + .05) * (l + .05) < 1.05 * .05;
    }

    // A flat colour occupying at least a third of the entire strip wins.
    // Ignore translucent pixels when counting, keeping them in the denominator.
    public static int? CommonColor(ReadOnlySpan<byte> bgra)
    {
        if (bgra.IsEmpty || bgra.Length % 4 != 0) return null;
        var counts = new Dictionary<int, int>();
        int best = 0, maximum = 0;
        for (var i = 0; i < bgra.Length; i += 4)
        {
            if (bgra[i + 3] <= 250) continue;
            var rgb = bgra[i + 2] << 16 | bgra[i + 1] << 8 | bgra[i];
            var count = counts[rgb] = counts.GetValueOrDefault(rgb) + 1;
            if (count > maximum) (best, maximum) = (rgb, count);
        }
        return maximum * 3 >= bgra.Length / 4 ? best : null;
    }
}
