using System.Globalization;

namespace Search.Core;

public enum CaptureKind { Area, Element, Visible, Page }

public readonly record struct CaptureRect(double X, double Y, double Width, double Height)
{
    internal bool IsFinite => double.IsFinite(X) && double.IsFinite(Y) &&
        double.IsFinite(Width) && double.IsFinite(Height);

    internal CaptureRect Within(CaptureRect bounds)
    {
        var left = Math.Max(X, bounds.X);
        var top = Math.Max(Y, bounds.Y);
        return new(left, top, Math.Min(X + Width, bounds.X + bounds.Width) - left,
            Math.Min(Y + Height, bounds.Y + bounds.Height) - top);
    }

    public static CaptureRect Between(double x, double y, double endX, double endY) =>
        new(Math.Min(x, endX), Math.Min(y, endY), Math.Abs(x - endX), Math.Abs(y - endY));
}

// CSS coordinates relative to the layout viewport. The visual viewport
// describes the part under the pointer when the page is pinch-zoomed.
public readonly record struct CaptureMetrics(double Width, double Height, double ScrollX = 0, double ScrollY = 0,
    double OffsetX = 0, double OffsetY = 0, double Scale = 1)
{
    public CaptureRect FromView(CaptureRect view, double zoom) =>
        new(view.X / (Scale * zoom) + OffsetX, view.Y / (Scale * zoom) + OffsetY,
            view.Width / (Scale * zoom), view.Height / (Scale * zoom));
}

public readonly record struct CapturePlan(CaptureRect View, CaptureRect Document, double OutputWidth, double ClipScale,
    bool Cropped)
{
    public double OutputHeight => View.Height * OutputWidth / View.Width;
}

public static class CaptureGeometry
{
    public const double Tallest = 30_000;
    public const long PixelBudget = 64_000_000;

    public static CapturePlan? Plan(CaptureKind kind, CaptureRect rect, CaptureMetrics metrics,
        double zoom, double backing, double tallest = Tallest, long budget = PixelBudget)
    {
        var bounds = new CaptureRect(-metrics.ScrollX, -metrics.ScrollY, metrics.Width, metrics.Height);
        var factor = metrics.Scale * zoom;
        if (!Enum.IsDefined(kind) || !rect.IsFinite || !bounds.IsFinite || !double.IsFinite(metrics.OffsetX) ||
            !double.IsFinite(metrics.OffsetY) || !double.IsFinite(factor) || !double.IsFinite(backing) ||
            !double.IsFinite(tallest) || zoom <= 0 || metrics.Scale <= 0 || backing <= 0 || budget < 1 || tallest < 2)
            return null;
        if (bounds.Width <= 0 || bounds.Height <= 0) bounds = rect;
        var css = kind == CaptureKind.Page ? bounds : rect.Within(bounds);
        if (css.Width < 2 || css.Height < 2) return null;
        var x = (css.X - metrics.OffsetX) * factor;
        var y = (css.Y - metrics.OffsetY) * factor;
        var width = Math.Ceiling(x + css.Width * factor) - Math.Floor(x);
        var height = Math.Ceiling(y + css.Height * factor) - Math.Floor(y);
        if (width < 2 || height < 2 || !double.IsFinite(width) || !double.IsFinite(height)) return null;

        var cropped = height / metrics.Scale > tallest;
        if (cropped) height = Math.Floor(tallest * metrics.Scale);
        var output = kind == CaptureKind.Page ? Math.Round(width / metrics.Scale, MidpointRounding.AwayFromZero) : width;
        var pixels = output * output / width * height * backing * backing;
        if (pixels > budget) output = Math.Floor(output * Math.Sqrt(budget / pixels));
        if (output < 1 || height < 1 || !double.IsFinite(output)) return null;
        var view = new CaptureRect(Math.Floor(x), Math.Floor(y), width, height);
        var doc = new CaptureRect(Math.Max(0, css.X + metrics.ScrollX), Math.Max(0, css.Y + metrics.ScrollY),
            css.Width, Math.Min(css.Height, height / factor));
        // The document stays in CSS coordinates until the compositor call.
        // Only a selected part keeps the pinch scale.
        return new(view, doc, output, output / width * metrics.Scale, cropped);
    }

    public static string FileName(DateTimeOffset date) =>
        "Capture " + date.ToString("yyyy-MM-dd 'at' HH.mm.ss", CultureInfo.InvariantCulture) + ".png";

    public static async Task<string?> Save(byte[] png, string folder, DateTimeOffset date, bool copyOnly)
    {
        if (copyOnly) return null;
        Directory.CreateDirectory(folder);
        var temp = Path.Combine(folder, ".search-capture-" + Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            await File.WriteAllBytesAsync(temp, png).ConfigureAwait(false);
            // Reserve by moving without replacement. Another window may save
            // during the same second after the available-name check.
            for (var attempt = 0; ; attempt++)
            {
                var path = Loot.AvailablePath(folder, FileName(date));
                try { File.Move(temp, path); return path; }
                catch (IOException) when (attempt < 10 && File.Exists(path)) { }
            }
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
    }
}
