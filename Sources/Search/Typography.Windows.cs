namespace Search.Windows;

// SwiftUI chooses text and display optical sizes for its system font. Use
// those faces when installed and keep the fallback private to the app.
internal static class ChromeFonts
{
    internal static readonly FontFamily BundledText = Bundled("Inter");
    internal static readonly FontFamily BundledDisplay = Bundled("Inter Display");
    internal static readonly FontFamily Text = Installed("SF Pro Text") ?? Installed("SF Pro") ?? BundledText;
    internal static readonly FontFamily Display = Installed("SF Pro Display", heading: true) ??
        (Text == BundledText ? BundledDisplay : Text);
    internal static readonly FontFamily Mono = Installed("SF Mono") ?? new FontFamily("Consolas");

    private static FontFamily Bundled(string name) =>
        new(new Uri("pack://application:,,,/"), "./Fonts/#" + name);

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
