namespace Search.Core;

public enum FloatStyle { Search, System }

public sealed partial class Preferences
{
    public bool FloatsOnLeave { get; set; } = true;
    public bool FloatsAway { get; set; }
    public bool FloatMinimizes { get; set; } = true;
    public bool FloatFlicks { get; set; } = true;
    public FloatStyle FloatStyle { get; set; }
    public bool FloatYouTubeSkipAd { get; set; }
    public bool MeetPiP { get; set; } = true;
    public FloatFrame? FloatFrame { get; set; }
}

public enum FloatEdge { Left, Right, Top, Bottom, TopLeft, TopRight, BottomLeft, BottomRight }

/// Display-independent coordinates with a top-left origin, like WPF.
public readonly record struct FloatFrame(double X, double Y, double Width, double Height)
{
    public bool Fits(FloatFrame area)
    {
        if (!double.IsFinite(X + Y + Width + Height) || Width < 260 || Height < 146 ||
            Width > area.Width || Height > area.Height) return false;
        var width = Math.Min(X + Width, area.X + area.Width) - Math.Max(X, area.X);
        var height = Math.Min(Y + Height, area.Y + area.Height) - Math.Max(Y, area.Y);
        return width > 0 && height > 0 && width * height >= Width * Height * .5;
    }

    public FloatFrame Kept(FloatFrame area) => this with
    {
        X = Math.Max(area.X, Math.Min(X, area.X + area.Width - Width)),
        Y = Math.Max(area.Y, Math.Min(Y, area.Y + area.Height - Height))
    };

    public FloatEdge? PointerHandle(double x, double y)
    {
        const double edge = 10, corner = 26, topClear = 14;
        if (Width <= corner * 2 || Height <= corner * 2 || x < 0 || y < 0 || x >= Width || y >= Height)
            return null;
        var right = Width - x;
        var bottom = Height - y;
        if (x < corner && bottom < corner) return FloatEdge.BottomLeft;
        if (right < corner && bottom < corner) return FloatEdge.BottomRight;
        if (x < corner && y < topClear || x < topClear && y < corner) return FloatEdge.TopLeft;
        if (right < corner && y < topClear || right < topClear && y < corner) return FloatEdge.TopRight;
        if (x < edge) return FloatEdge.Left;
        if (right < edge) return FloatEdge.Right;
        if (y < edge) return FloatEdge.Top;
        if (bottom < edge) return FloatEdge.Bottom;
        return null;
    }

    public FloatFrame Docked(FloatFrame area, bool right) => this with
    {
        X = right ? area.X + area.Width - 10 : area.X - Width + 10
    };

    public bool CanDock(FloatFrame area, bool right, IEnumerable<FloatFrame> screens)
    {
        var beside = right ? area.X + area.Width : area.X - Width;
        var top = Y;
        var bottom = Y + Height;
        var far = beside + Width;
        return !screens.Any(screen =>
            !(screen.X <= area.X && screen.Y <= area.Y && screen.X + screen.Width >= area.X + area.Width &&
                screen.Y + screen.Height >= area.Y + area.Height) &&
            screen.X < far && screen.X + screen.Width > beside &&
            screen.Y < bottom && screen.Y + screen.Height > top);
    }

    public bool Crosses(FloatFrame kept, FloatFrame screen, IEnumerable<FloatFrame> screens)
    {
        var sideways = X < kept.X ? screen.X - 2 : screen.X + screen.Width;
        var vertical = Y < kept.Y ? screen.Y - 2 : screen.Y + screen.Height;
        var across = new FloatFrame(sideways, Y, 2, Height);
        var down = new FloatFrame(X, vertical, Width, 2);
        var movedSideways = X != kept.X;
        var movedVertically = Y != kept.Y;
        return screens.Any(other => other != screen &&
            (movedSideways && Overlaps(across, other) || movedVertically && Overlaps(down, other)));

        static bool Overlaps(FloatFrame a, FloatFrame b) => a.X < b.X + b.Width && a.X + a.Width > b.X &&
            a.Y < b.Y + b.Height && a.Y + a.Height > b.Y;
    }

    public FloatFrame Stretched(FloatFrame area)
    {
        var kept = Kept(area);
        return this with { X = kept.X + Give(X - kept.X), Y = kept.Y + Give(Y - kept.Y) };

        static double Give(double over) => Math.CopySign(28 * (1 - Math.Exp(-.55 * Math.Abs(over) / 28)), over);
    }

    public FloatFrame Magnify(double factor, double anchorX, double anchorY, double maxWidth)
    {
        var width = Math.Clamp(Width * factor, 260, Math.Max(260, maxWidth));
        var scale = width / Width;
        return new FloatFrame(anchorX - (anchorX - X) * scale, anchorY - (anchorY - Y) * scale, width, Height * scale);
    }

    public FloatFrame Corner(FloatFrame area, double dx, double dy, double margin = 12)
    {
        var right = Math.Abs(dx) >= .4 * Math.Abs(dy) ? dx > 0 : X + Width / 2 > area.X + area.Width / 2;
        var bottom = Math.Abs(dy) >= .4 * Math.Abs(dx) ? dy > 0 : Y + Height / 2 > area.Y + area.Height / 2;
        return (this with
        {
            X = area.X + (right ? area.Width - Width - margin : margin),
            Y = area.Y + (bottom ? area.Height - Height - margin : margin)
        }).Kept(area);
    }

    public FloatFrame Tuck(FloatFrame area)
    {
        if (Width <= 230) return this;
        var height = 220 * Height / Width;
        return new FloatFrame(X + Width - 220, Y + Height - height, 220, height).Kept(area);
    }

    // Resize a corner continuously even as the pointer crosses either axis.
    // Edges keep the opposite edge fixed and centre the other dimension.
    public FloatFrame Resize(FloatEdge edge, double dx, double dy, double maxWidth)
    {
        var left = edge is FloatEdge.Left or FloatEdge.TopLeft or FloatEdge.BottomLeft;
        var right = edge is FloatEdge.Right or FloatEdge.TopRight or FloatEdge.BottomRight;
        var top = edge is FloatEdge.Top or FloatEdge.TopLeft or FloatEdge.TopRight;
        var bottom = edge is FloatEdge.Bottom or FloatEdge.BottomLeft or FloatEdge.BottomRight;
        var ratio = Height / Width;
        var across = left ? -dx : right ? dx : 0;
        var down = (top ? -dy : bottom ? dy : 0) / ratio;
        var change = across >= 0 && down >= 0 ? Math.Max(across, down)
            : across <= 0 && down <= 0 ? Math.Min(across, down) : across + down;
        var width = Math.Clamp(Width + change, 260, Math.Max(260, maxWidth));
        var height = width * ratio;
        return new FloatFrame(X + (left ? 1 : right ? 0 : .5) * (Width - width),
            Y + (top ? 1 : bottom ? 0 : .5) * (Height - height), width, height);
    }
}

public enum FloatReason { Command, LeaveTab, LeaveWindow }

public static class FloatPolicy
{
    public static bool OffersChoice(Preferences prefs, Uri? page, bool isPrivate) =>
        !isPrivate && page is { IsAbsoluteUri: true, Scheme: "https" or "http" } &&
        (prefs.FloatsOnLeave || prefs.FloatsAway || prefs.MeetPiP && MeetPiP.Applies(page));

    public static bool MayLift(Preferences prefs, Uri? page, FloatReason reason, bool isPrivate, bool grounded)
    {
        if (page is not { IsAbsoluteUri: true, Scheme: "https" or "http" or "file" }) return false;
        if (reason == FloatReason.Command) return true;
        // An automatic window is visible over other applications. Private
        // sessions only put content there after an explicit command.
        if (isPrivate || grounded) return false;
        if (MeetPiP.Applies(page)) return reason == FloatReason.LeaveTab && prefs.MeetPiP;
        return reason == FloatReason.LeaveTab ? prefs.FloatsOnLeave : prefs.FloatsAway;
    }
}
