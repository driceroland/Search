using System.Windows.Documents;

namespace Search.Windows;

internal static class Symbols
{
    private const double FaceSize = 12;
    private const string Circle = "M6,1.2 A4.8,4.8 0 1 1 6,10.8 A4.8,4.8 0 1 1 6,1.2 Z";

    // The paths share a 12 DIP drawing area. Each outline has its own optical margins.
    private static readonly IReadOnlyDictionary<string, Geometry> Outlines = new Dictionary<string, Geometry>(StringComparer.Ordinal)
    {
        ["sidebar.left"] = Outline("""
            M2.3,2.25 H9.7 Q11,2.25 11,3.55 V8.45 Q11,9.75 9.7,9.75 H2.3 Q1,9.75 1,8.45 V3.55 Q1,2.25 2.3,2.25 Z
            M4.45,2.3 V9.7 M2.6,4.45 H2.85 M2.6,6 H2.85 M2.6,7.55 H2.85
            """),
        ["sidebar.right"] = Outline("""
            M2.3,2.25 H9.7 Q11,2.25 11,3.55 V8.45 Q11,9.75 9.7,9.75 H2.3 Q1,9.75 1,8.45 V3.55 Q1,2.25 2.3,2.25 Z
            M7.55,2.3 V9.7 M9.15,4.45 H9.4 M9.15,6 H9.4 M9.15,7.55 H9.4
            """),
        ["chevron.left"] = Outline("M7.65,2.55 L4.2,6 L7.65,9.45"),
        ["chevron.right"] = Outline("M4.35,2.55 L7.8,6 L4.35,9.45"),
        ["chevron.down"] = Outline("M2.55,4.35 L6,7.8 L9.45,4.35"),
        ["arrow.clockwise"] = Outline("M9.7,6.2 A3.8,3.8 0 1 1 8.2,3 M8.2,1.2 V3 H6.35"),
        ["xmark"] = Outline("M2.85,2.85 L9.15,9.15 M9.15,2.85 L2.85,9.15"),
        ["plus"] = Outline("M6,2.45 V9.55 M2.45,6 H9.55"),
        ["folder"] = Outline("""
            M.9,3.1 Q.9,2.1 1.9,2.1 H4.35 Q4.7,2.1 5,2.45 L5.55,3.05 H10.1 Q11.1,3.05 11.1,4.05
            V8.7 Q11.1,9.7 10.1,9.7 H1.9 Q.9,9.7 .9,8.7 Z M1,4.35 H11
            """),
        ["gearshape"] = Outline("""
            M4.49,2.35 L5.04,2.17 5.31,1.10 6.69,1.10 6.96,2.17
            7.51,2.35 8.03,2.61 8.98,2.05 9.95,3.02 9.39,3.97
            9.65,4.49 9.83,5.04 10.90,5.31 10.90,6.69 9.83,6.96
            9.65,7.51 9.39,8.03 9.95,8.98 8.98,9.95 8.03,9.39
            7.51,9.65 6.96,9.83 6.69,10.90 5.31,10.90 5.04,9.83
            4.49,9.65 3.97,9.39 3.02,9.95 2.05,8.98 2.61,8.03
            2.35,7.51 2.17,6.96 1.10,6.69 1.10,5.31 2.17,5.04
            2.35,4.49 2.61,3.97 2.05,3.02 3.02,2.05 3.97,2.61 Z
            M6,4.35 A1.65,1.65 0 1 1 6,7.65 A1.65,1.65 0 1 1 6,4.35 Z
            """),
        ["bookmark"] = Outline("M3.3,1.4 H8.7 Q9.45,1.4 9.45,2.15 V10.5 L6,8.25 L2.55,10.5 V2.15 Q2.55,1.4 3.3,1.4 Z"),
        ["book"] = Outline("""
            M6,2.9 C4.7,1.65 2.6,1.6 1.15,2.05 V9.65 C2.85,9.15 4.7,9.35 6,10.45
            C7.3,9.35 9.15,9.15 10.85,9.65 V2.05 C9.4,1.6 7.3,1.65 6,2.9 V10.45
            """),
        ["arrow.down.circle"] = Outline(Circle + " M6,3.6 V8.3 M4.1,6.45 L6,8.35 L7.9,6.45"),
        ["puzzlepiece.extension"] = Outline("""
            M1.2,2.35 H7.1 Q8,2.35 8,3.25 V4.45 H9.55 A1.55,1.55 0 0 1 9.55,7.55 H8 V8.75
            Q8,9.65 7.1,9.65 H1.2 V7.55 H2.05 A1.55,1.55 0 0 0 2.05,4.45 H1.2 Z
            """),
        ["person.crop.circle"] = Outline(Circle + """
             M6,3.35 A1.4,1.4 0 1 1 6,6.15 A1.4,1.4 0 1 1 6,3.35 Z
             M2.95,9.6 C3.1,7.9 4.3,7.2 6,7.2 C7.7,7.2 8.9,7.9 9.05,9.6
            """),
        ["circle"] = Outline(Circle),
        ["clock"] = Outline(Circle + " M6,3.35 V6 L7.85,7.05"),
    };

    internal static FrameworkElement Draw(string glyph, string brush = "Muted", double size = FaceSize) =>
        Outlines.TryGetValue(glyph, out var outline) ? new Glyph(outline, brush, size) : Design.Icon(glyph, brush, size);

    private static Geometry Outline(string path)
    {
        var geometry = Geometry.Parse(path);
        geometry.Freeze();
        return geometry;
    }

    private sealed class Glyph : FrameworkElement
    {
        private static readonly DependencyProperty ForegroundProperty = TextElement.ForegroundProperty.AddOwner(
            typeof(Glyph), new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender));
        private readonly Geometry outline;
        private readonly double size;

        internal Glyph(Geometry outline, string brush, double size)
        {
            this.outline = outline;
            this.size = size;
            Width = Height = size;
            HorizontalAlignment = HorizontalAlignment.Center;
            VerticalAlignment = VerticalAlignment.Center;
            Design.Use(this, ForegroundProperty, brush);
        }

        protected override void OnRender(DrawingContext drawing)
        {
            // Like TextBlock, the full icon box participates in normal WPF hit testing.
            drawing.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
            if (GetValue(ForegroundProperty) is not Brush stroke) return;

            var face = Math.Min(size, Math.Min(RenderSize.Width, RenderSize.Height));
            var scale = face / FaceSize;
            drawing.PushTransform(new MatrixTransform(scale, 0, 0, scale,
                (RenderSize.Width - face) / 2, (RenderSize.Height - face) / 2));
            var pen = new Pen(stroke, .95)
            {
                StartLineCap = PenLineCap.Round,
                EndLineCap = PenLineCap.Round,
                LineJoin = PenLineJoin.Round
            };
            drawing.DrawGeometry(null, pen, outline);
            drawing.Pop();
        }
    }
}
