namespace Search.Core;

public static class Omnibox
{
    public const double FieldFontSize = 15.5;
    public const double FieldWidth = 560;
    public const double FieldHeight = 50;
    public const double SuggestionGap = 8;
    public static double FieldTop(double height, bool high) =>
        Math.Max(0, high ? height * .24 : (height - 60 - FieldHeight) / 2);
    public static double Width(double room, double scale = 1) => Math.Min(FieldWidth * scale, Math.Max(0, room - 28));
    public static bool ClearsColumn(double window, double column) => column <= 0 || (window - Width(window)) / 2 >= column + 14;

    public static double WindowCentreOffset(double windowWidth, double paneLeft, double paneWidth, double fieldWidth)
    {
        var fieldLeft = (windowWidth - fieldWidth) / 2;
        if (fieldLeft < paneLeft + 14 || fieldLeft + fieldWidth > paneLeft + paneWidth - 14) return 0;
        return (windowWidth - paneWidth) / 2 - paneLeft;
    }

    public static string WithoutWww(string address) =>
        address.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? address[4..] : address;

    public static (string Lead, string Detail) PlaceWords(string title, string key)
    {
        var address = WithoutWww(key);
        title = title.Trim();
        var bare = address.EndsWith('/') ? address[..^1] : address;
        return title.Length == 0 || title.Equals(bare, StringComparison.OrdinalIgnoreCase)
            ? (address, "") : (title, address);
    }
}
