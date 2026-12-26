namespace Search.Core;

public static class Fold
{
    public const double Edge = 6;
    public const double Overshoot = 48;
    public const int DwellMilliseconds = 50;
    public const int GraceMilliseconds = 65;
    public static bool Floats(bool folded, bool fillsScreen, bool cards, bool sidebar, bool floating) =>
        folded && !fillsScreen && (cards || sidebar && floating);

    public static TimeSpan Duration(bool opening, bool slides, bool instant, bool systemReducesMotion) =>
        !slides || instant ? TimeSpan.Zero :
        TimeSpan.FromMilliseconds(systemReducesMotion ? 200 : opening ? 260 : 220);
    public readonly record struct Pointer(double X, double Y);
    public readonly record struct Bounds(double Width, double Height);

    public static bool EdgeWatched(bool sidebar, bool hides, bool staysPut, bool peeking) =>
        !sidebar || hides || !staysPut || peeking;

    public static bool AgainstScreenEdge(double left, double right, double screenLeft, double screenRight, bool onRight) =>
        onRight ? right >= screenRight - 1 : left <= screenLeft + 1;

    public static bool Flung(Pointer? from, Pointer to, Bounds size, bool right)
    {
        if (from is not { } last || last.X < 0 || last.X >= size.Width || last.Y < 0 || last.Y >= size.Height) return false;
        var edge = right ? size.Width : 0;
        if ((right ? to.X <= edge : to.X >= edge) || to.X == last.X) return false;
        var along = (edge - last.X) / (to.X - last.X);
        var crossing = last.Y + (to.Y - last.Y) * along;
        return crossing >= 0 && crossing < size.Height;
    }

    public static bool Reveal(Pointer? from, Pointer to, Bounds size, bool right, bool againstScreen)
    {
        var distance = right ? size.Width - to.X : to.X;
        if (to.Y >= 0 && to.Y < size.Height && distance >= 0 && distance < Edge) return true;
        if (againstScreen) return false;
        return (to.Y >= 0 && to.Y < size.Height && distance < 0 && distance > -Overshoot) ||
            Flung(from, to, size, right);
    }
}
