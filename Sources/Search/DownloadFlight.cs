namespace Search.Core;

public sealed partial class Preferences
{
    public bool AnimatesDownloads { get; set; }
}

public static class DownloadFlight
{
    public const double NormalDuration = .6, LightDuration = .4;
    public const double Lift = 90, Roof = 6, FadeIn = .2, FadeOut = .12;
    public const double Swell = 1.55, Landing = .5, IconSize = 32;
    public const double PressAge = 2, Check = .16 + .9, CheckFade = .16;
    public const double EdgeSize = 24, EdgeInset = 12, EdgeTravel = 36, EdgeRoom = EdgeSize + 10;
    public const double EdgeIn = .2, EdgeOut = .26;

    public static double Duration(bool light) => light ? LightDuration : NormalDuration;

    public static bool CanLaunch(bool enabled, bool reduced, bool popup, bool visible, double age) =>
        enabled && !reduced && !popup && visible && age is >= 0 and < PressAge;

    public static (double X, double Y) EdgeCenter(double width, double height, bool right)
    {
        const double inset = EdgeInset + EdgeSize / 2;
        return (right ? width - inset : inset, height - inset);
    }

    public static (double X, double Y) Point((double X, double Y) from, (double X, double Y) to,
        double t, double lift = Lift)
    {
        var e = Glide(t);
        var u = 1 - e;
        var bendX = (from.X + to.X) / 2;
        var bendY = Math.Max(Roof, Math.Min(from.Y, to.Y) - lift * 2);
        return (u * u * from.X + 2 * u * e * bendX + e * e * to.X,
                u * u * from.Y + 2 * u * e * bendY + e * e * to.Y);
    }

    public static double Glide(double t) => t < .5 ? 4 * t * t * t : 1 - Math.Pow(-2 * t + 2, 3) / 2;

    public static double Scale(double t) =>
        (1 + (Landing - 1) * t) * (1 + (Swell - 1) * Math.Sin(Math.PI * Math.Min(1, t * 1.15)));

    public static double Opacity(double t)
    {
        var coming = 1 - Math.Pow(1 - Math.Min(1, t / FadeIn), 2);
        var going = t > 1 - FadeOut ? (1 - t) / FadeOut : 1;
        return Math.Max(0, Math.Min(coming, going));
    }
}
