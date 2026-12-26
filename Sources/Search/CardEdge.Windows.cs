namespace Search.Windows;

/// <summary>Draws the page-card chrome while its contents stay in the normal WPF visual tree.</summary>
internal sealed class CardEdge : Border
{
    private const double EdgeOpacity = .08;
    private const double ShadowOpacity = .07;
    private const int ShadowRadius = 6;
    private const double ShadowOffset = 1;

    private static readonly Pen[] ShadowPens = CreateShadowPens();
    private readonly EdgeVisual edge = new();
    private StreamGeometry? outline;
    private bool softShadow;
    internal bool UseHairline { get; init; }

    internal CardEdge()
    {
        UseLayoutRounding = true;
        SetResourceReference(BorderBrushProperty, "Ink");
        AddVisualChild(edge);
    }

    internal void SetCard(double radius, bool softShadow = false)
    {
        CornerRadius = new CornerRadius(radius);
        if (this.softShadow == softShadow) return;
        this.softShadow = softShadow;
        InvalidateVisual();
    }

    // Home uses a transparent background when the wallpaper continues into the chrome.
    internal bool GlassPage
    {
        get => glassPage;
        set
        {
            if (glassPage == value) return;
            glassPage = value;
            InvalidateArrange();
        }
    }
    private bool glassPage;
    internal bool HasCard => CornerRadius.TopLeft > 0 && (GlassPage ||
        Background is { Opacity: > 0 } and not SolidColorBrush { Color.A: 0 });

    protected override int VisualChildrenCount => base.VisualChildrenCount + 1;

    protected override Visual GetVisualChild(int index) => index == base.VisualChildrenCount ? edge : base.GetVisualChild(index);

    protected override Size ArrangeOverride(Size size)
    {
        var arranged = base.ArrangeOverride(size);
        var bounds = new Rect(arranged);
        var radius = CornerRadius.TopLeft;
        outline = HasCard && bounds.Width > 0 && bounds.Height > 0 ? Outline(bounds, radius) : null;
        if (Child is { } content) content.Clip = outline;

        using var drawing = edge.RenderOpen();
        if (outline is not null && BorderBrush is { } ink)
        {
            // Stroke inside the clipping path so it changes no layout or WebView2 viewport size.
            var pixel = UseHairline ? 1 : 1 / VisualTreeHelper.GetDpi(this).DpiScaleX;
            var keyline = new StreamGeometry();
            using (var path = keyline.Open())
            {
                AddOutline(path, bounds, radius);
                if (bounds.Width > 2 * pixel && bounds.Height > 2 * pixel)
                {
                    bounds.Inflate(-pixel, -pixel);
                    AddOutline(path, bounds, Math.Max(0, radius - pixel));
                }
            }
            keyline.Freeze();
            drawing.PushOpacity(UseHairline ? 1 : EdgeOpacity);
            drawing.DrawGeometry(ink, null, keyline);
            drawing.Pop();
        }
        return arranged;
    }

    protected override void OnDpiChanged(DpiScale oldDpi, DpiScale newDpi)
    {
        base.OnDpiChanged(oldDpi, newDpi);
        InvalidateVisual();
    }

    protected override void OnRender(DrawingContext drawing)
    {
        if (outline is null)
        {
            drawing.DrawRectangle(Background, null, new Rect(RenderSize));
            return;
        }

        if (softShadow)
        {
            // Render just the perimeter behind the ground. An Effect would allocate a bitmap for the page.
            drawing.PushTransform(new TranslateTransform(0, ShadowOffset));
            foreach (var pen in ShadowPens) drawing.DrawGeometry(null, pen, outline);
            drawing.Pop();
        }
        drawing.DrawGeometry(Background, null, outline);
    }

    protected override HitTestResult? HitTestCore(PointHitTestParameters hit) =>
        outline is not null && !outline.FillContains(hit.HitPoint) ? null : base.HitTestCore(hit);

    private static StreamGeometry Outline(Rect bounds, double radius)
    {
        var geometry = new StreamGeometry();
        using (var path = geometry.Open()) AddOutline(path, bounds, radius);
        geometry.Freeze();
        return geometry;
    }

    private static void AddOutline(StreamGeometryContext path, Rect bounds, double radius)
    {
        // A continuous corner meets the straight side with zero curvature. Its transition
        // starts before the tangent point of a circular corner with the same radius.
        var span = Math.Min(radius * 1.53, Math.Min(bounds.Width, bounds.Height) / 2);
        Point topLeft = bounds.TopLeft + new Vector(span, 0);
        path.BeginFigure(topLeft, isFilled: true, isClosed: true);
        Corner(bounds.TopRight - new Vector(span, 0), new(1, 0), new(0, 1));
        Corner(bounds.BottomRight - new Vector(0, span), new(0, 1), new(-1, 0));
        Corner(bounds.BottomLeft + new Vector(span, 0), new(-1, 0), new(0, -1));
        Corner(bounds.TopLeft + new Vector(0, span), new(0, -1), new(1, 0));

        void Corner(Point start, Vector along, Vector turn)
        {
            path.LineTo(start, isStroked: true, isSmoothJoin: true);
            if (span == 0) return;
            Point At(double x, double y) => start + (span * x) * along + (span * y) * turn;
            path.BezierTo(At(.40, 0), At(.56, 0), At(.78, .22), isStroked: true, isSmoothJoin: true);
            path.BezierTo(At(1, .44), At(1, .60), At(1, 1), isStroked: true, isSmoothJoin: true);
        }
    }

    private static Pen[] CreateShadowPens()
    {
        var pens = new List<Pen>();
        var covered = 0d;
        for (var width = ShadowRadius; width > 0; width--)
        {
            // A blurred opaque half-plane reaches half its alpha at the silhouette.
            var falloff = 1 - (width - .5) / ShadowRadius;
            var opacity = .5 * ShadowOpacity * falloff * falloff;
            var brush = new SolidColorBrush(Colors.Black) { Opacity = (opacity - covered) / (1 - covered) };
            var pen = new Pen(brush, width * 2);
            pen.Freeze();
            pens.Add(pen);
            covered = opacity;
        }
        return pens.ToArray();
    }

    private sealed class EdgeVisual : DrawingVisual
    {
        protected override HitTestResult? HitTestCore(PointHitTestParameters hit) => null;
        protected override GeometryHitTestResult? HitTestCore(GeometryHitTestParameters hit) => null;
    }
}
