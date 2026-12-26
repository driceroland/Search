using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("hiding.shapes")] public bool HidingShapes { get; set; }
}

public readonly record struct HiddenPanelSpot(bool Leading, double X = 0, double Y = 0)
{
    public const double Width = 380, Margin = 14;

    public static HiddenPanelSpot Open(IEnumerable<Veil> veils)
    {
        var right = veils.Sum(v => v.Note?.Split(' ', StringSplitOptions.RemoveEmptyEntries).LastOrDefault() switch
        {
            "right" => 1, "left" => -1, _ => 0
        });
        return new(right > 0);
    }

    public HiddenPanelSpot Kept(double dx, double dy, double roomWidth, double roomHeight, double strip = 52)
    {
        var across = Math.Max(0, roomWidth - Width - 2 * Margin);
        return new(Leading, Leading ? Math.Clamp(X + dx, 0, across) : Math.Clamp(X + dx, -across, 0),
            Math.Clamp(Y + dy, -strip, Math.Max(0, roomHeight - strip - 8 - 60)));
    }
}
