namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static void CheckTypography()
    {
        foreach (var (family, name) in new[] { (ChromeFonts.BundledText, "Inter"), (ChromeFonts.BundledDisplay, "Inter Display") })
        {
            foreach (var weight in new[] { FontWeights.Regular, FontWeights.Medium, FontWeights.SemiBold, FontWeights.Bold })
            {
                var face = Face(family, weight);
                Check(face.FontUri.Scheme == "pack" && face.Weight == weight &&
                    face.FamilyNames.Values.Contains(name) && face.StyleSimulations == StyleSimulations.None,
                    $"Expected packaged {name} {weight}, got {face.FontUri}, {face.Weight}, {face.StyleSimulations}.");
            }
        }

        var label = Design.Text("Search", size: 12.5);
        var field = Design.Entry("Address");
        var pill = Design.ActionPill("Select", "Select", () => { });
        var heading = Design.Text("Welcome to Search", size: 24);
        Check(label.FontFamily == Design.SmallText && field.FontFamily == label.FontFamily &&
            pill.FontFamily == label.FontFamily && ((TextBlock)pill.Content).FontFamily == label.FontFamily &&
            heading.FontFamily == Design.DisplayText && Design.Icon("\uE700").FontFamily == Design.Symbols,
            "The field, button, small label and heading use the matching optical sizes and leave symbols alone.");
        var normal = Face(label.FontFamily, FontWeights.Regular);
        var title = Face(heading.FontFamily, FontWeights.Bold);
        Check(normal.Weight == FontWeights.Regular && normal.FamilyNames.Values.Any(n => n is "SF Pro Text" or "SF Pro" or "Inter") &&
            title.FamilyNames.Values.Any(n => n is "SF Pro Display" or "SF Pro Text" or "SF Pro" or "Inter Display"),
            "The chrome resolves to SF Pro or to its packaged fallback.");

        static GlyphTypeface Face(FontFamily family, FontWeight weight)
        {
            var face = new Typeface(family, FontStyles.Normal, weight, FontStretches.Normal);
            return face.TryGetGlyphTypeface(out var glyph) ? glyph :
                throw new InvalidOperationException($"Could not resolve {family.Source} {weight} in the app.");
        }
    }
}
