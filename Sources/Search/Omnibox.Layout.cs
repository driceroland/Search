namespace Search.Core;

public static class Omnibox
{
    public const double FieldWidth = 560;
    public static double Width(double room, double scale = 1) => Math.Min(FieldWidth * scale, Math.Max(0, room - 28));
    public static bool ClearsColumn(double window, double column) => column <= 0 || (window - Width(window)) / 2 >= column + 14;
}
