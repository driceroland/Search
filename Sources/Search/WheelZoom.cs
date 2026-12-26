namespace Search.Core;

public static class WheelZoom
{
    public record struct Notch(bool Command, bool OtherModifiers, bool Precise, bool Phased, double DeltaY);

    public const double Step = 1.1;

    public static double? Factor(Notch notch, bool on)
    {
        if (!on || !notch.Command || notch.OtherModifiers || notch.Precise || notch.Phased || notch.DeltaY == 0)
            return null;
        return notch.DeltaY > 0 ? Step : 1 / Step;
    }
}
