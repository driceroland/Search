using System.Globalization;
using System.Text.Json.Serialization;

namespace Search.Core;

public enum AddressWidth { Small, Medium }

public static class AddressLine
{
    public const double Height = 28;
    public const double After = 8;
    public const double SuggestionGap = 4;

    public enum Style { Full, Centred, Pill }

    public static Style Look(bool siteOnly, bool arc, bool inColumn) => !siteOnly ? Style.Full :
        arc && inColumn ? Style.Pill : Style.Centred;

    public static double CentreShift(double roomWidth, double contentWidth, double distanceToWindowCentre)
    {
        var limit = Math.Min(roomWidth / 4, Math.Max(0, (roomWidth - contentWidth) / 2));
        return Math.Clamp(distanceToWindowCentre, -limit, limit);
    }

    public static string Truncate(string text, bool preserveEnd, double width, Func<string, double> measure)
    {
        const string ellipsis = "…";
        if (measure(text) <= width) return text;
        if (measure(ellipsis) > width) return "";
        var edges = StringInfo.ParseCombiningCharacters(text);
        var best = ellipsis;
        int low = 1, high = edges.Length - 1;
        while (low <= high)
        {
            var count = low + (high - low) / 2;
            var tail = preserveEnd ? count : count / 2;
            var start = tail == 0 ? text.Length : edges[edges.Length - tail];
            var shown = preserveEnd ? ellipsis + text[start..] : text[..edges[(count + 1) / 2]] + ellipsis + text[start..];
            if (measure(shown) <= width)
            {
                best = shown;
                low = count + 1;
            }
            else high = count - 1;
        }
        return best;
    }
}

public sealed partial class Preferences
{
    [JsonPropertyName("address.pageColour"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool PageColourAddress { get; set; }
    [JsonIgnore] public bool TintsAddress => !ShowFullAddress || PageColourAddress;

    [JsonIgnore] public AddressWidth AddressWidth { get; set; }
    [JsonPropertyName("address.width")]
    public string AddressWidthName
    {
        get => AddressWidth == AddressWidth.Medium ? "medium" : "small";
        set => AddressWidth = value == "medium" ? AddressWidth.Medium : AddressWidth.Small;
    }
    [JsonIgnore] public double AddressLineWidth => AddressWidth == AddressWidth.Medium ? 340 : 220;
    [JsonIgnore] public bool Toolbar => Layout == TabLayout.Sidebar && AlwaysShowAddress && AddressAbovePage;

    public void ToggleToolbar()
    {
        if (Layout != TabLayout.Sidebar) return;
        if (Toolbar) AlwaysShowAddress = false;
        else AddressAbovePage = AlwaysShowAddress = true;
    }
}
