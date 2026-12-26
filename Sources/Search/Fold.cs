namespace Search.Core;

public static partial class Fold
{
    public const int DwellMilliseconds = (int)(Dwell * 1000);
    public const int GraceMilliseconds = (int)(Grace * 1000);
    public static bool FrontColumn(bool sidebar, bool key, bool main) => sidebar && (key || main);
    // Release coordinates have their origin at the lower left.
    public static bool Rising(Pointer? from, Pointer to) => from is { } last && last.Y < to.Y;
    public static bool EdgeBrings(int pressed) => (pressed & 1) == 0;
    public static bool? EdgeComes(double distance, bool? pageHas) => distance < TrueEdge ? true : !pageHas;
    public static double HiddenZone(bool againstScreen) => againstScreen ? ScreenEdge : HiddenEdge;
    public readonly record struct Display(double Left, double Top, double Right, double Bottom);

    public static double HiddenZone(Display window, Display? screen, IEnumerable<Display> screens, bool right, double y)
    {
        if (screen is not { } here || !AgainstScreenEdge(window.Left, window.Right, here.Left, here.Right, right))
            return HiddenEdge;
        var x = right ? here.Right + 1 : here.Left - 1;
        return HiddenZone(!screens.Any(other => other != here && x >= other.Left && x < other.Right &&
            y >= other.Top && y < other.Bottom));
    }

    public static bool IconsOpen(bool opened, bool over, double distance, double width, int pressed, bool holding) =>
        opened ? holding || over && distance >= 0 && distance < width :
            over && distance >= 0 && distance < Metrics.iconColumn && EdgeBrings(pressed);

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
