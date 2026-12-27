namespace Search.Windows;

// Use the installed optical sizes where available. A clean Windows install
// has Segoe UI even when SF Pro is unavailable.
internal static class ChromeFonts
{
    internal static readonly FontFamily Text = Installed("SF Pro Text") ?? Installed("SF Pro") ??
        new FontFamily("Segoe UI");
    internal static readonly FontFamily Display = Installed("SF Pro Display", heading: true) ??
        Text;
    internal static readonly FontFamily Mono = Installed("SF Mono") ?? new FontFamily("Consolas");

    private static FontFamily? Installed(string name, bool heading = false)
    {
        var system = new FontFamily(name);
        if (Usable(system)) return system;

        // WPF can omit per-user OpenType installations from SystemFontFamilies.
        var local = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Microsoft", "Windows", "Fonts");
        if (!Path.IsPathFullyQualified(local) || !Directory.Exists(local)) return null;
        var family = new FontFamily(new Uri(local + Path.DirectorySeparatorChar), "./#" + name);
        return Usable(family) ? family : null;

        bool Usable(FontFamily candidate)
        {
            try
            {
                var face = new Typeface(candidate, FontStyles.Normal,
                    heading ? FontWeights.Bold : FontWeights.Regular, FontStretches.Normal);
                return face.TryGetGlyphTypeface(out var glyph) &&
                    (heading || glyph.Weight == FontWeights.Regular) &&
                    glyph.FamilyNames.Values.Contains(name, StringComparer.OrdinalIgnoreCase);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
            {
                return false;
            }
        }
    }
}
