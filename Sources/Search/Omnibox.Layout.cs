namespace Search.Core;

public static class Omnibox
{
    public const double FieldWidth = 560;
    public const double FieldHeight = 50;
    public static double FieldTop(double height, bool high) =>
        Math.Max(0, high ? height * .24 : (height - 60 - FieldHeight) / 2);
    public static double Width(double room, double scale = 1) => Math.Min(FieldWidth * scale, Math.Max(0, room - 28));
    public static bool ClearsColumn(double window, double column) => column <= 0 || (window - Width(window)) / 2 >= column + 14;
}
