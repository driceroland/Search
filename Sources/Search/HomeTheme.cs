using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public enum HomeTheme { Off, Solid, Gradient, Image }
public enum FieldPosition { Centre, Upper }
public enum FieldSize { Small, Medium, Large }
public enum GradientPreset { Dusk, Sea, Peach, Mint, Mono }

[JsonConverter(typeof(HomeTuningConverter))]
public sealed record HomeTuning
{
    public double Intensity { get; init; } = 1;
    public string Solid { get; init; } = "#E8DFD0";
    public string GradientA { get; init; } = "#E9B8A0";
    public string GradientB { get; init; } = "#8E86B8";
    public double Angle { get; init; } = 150;
    public FieldPosition FieldPosition { get; init; }
    public FieldSize FieldSize { get; init; } = FieldSize.Medium;
    public double FieldClarity { get; init; }

    public double Scale => FieldSize switch { FieldSize.Small => .85, FieldSize.Large => 1.25, _ => 1 };

    public HomeTuning Apply(GradientPreset preset)
    {
        var (a, b, angle) = preset switch
        {
            GradientPreset.Sea => ("#BFE0DC", "#5E8FA8", 160),
            GradientPreset.Peach => ("#FBE0C8", "#F0A58F", 135),
            GradientPreset.Mint => ("#DDF0DC", "#8FC7AA", 140),
            GradientPreset.Mono => ("#F1EFEB", "#B9B5AE", 90),
            _ => ("#E9B8A0", "#8E86B8", 150)
        };
        return this with { GradientA = a, GradientB = b, Angle = angle };
    }
}

// Read the knobs separately so an unrecognized size in an imported setting
// cannot reset the user's chosen colours, position, or other preferences.
public sealed class HomeTuningConverter : JsonConverter<HomeTuning>
{
    public override bool HandleNull => true;
    public override HomeTuning Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        using var doc = JsonDocument.ParseValue(ref reader);
        var value = new HomeTuning();
        if (doc.RootElement.ValueKind != JsonValueKind.Object) return value;
        foreach (var item in doc.RootElement.EnumerateObject())
        {
            var text = item.Value.ValueKind == JsonValueKind.String ? item.Value.GetString() : null;
            var number = item.Value.ValueKind == JsonValueKind.Number &&
                item.Value.TryGetDouble(out var raw) && double.IsFinite(raw) ? raw : (double?)null;
            value = item.Name.ToLowerInvariant() switch
            {
                "intensity" when number is double amount => value with { Intensity = Math.Clamp(amount, 0, 1) },
                "solid" when text != null => value with { Solid = text },
                "gradienta" when text != null => value with { GradientA = text },
                "gradientb" when text != null => value with { GradientB = text },
                "angle" when number is double angle => value with { Angle = Math.Clamp(angle, 0, 360) },
                "fieldposition" when Enum.TryParse<FieldPosition>(text, true, out var pos) && Enum.IsDefined(pos)
                    => value with { FieldPosition = pos },
                "fieldsize" when Enum.TryParse<FieldSize>(text, true, out var size) && Enum.IsDefined(size)
                    => value with { FieldSize = size },
                "fieldclarity" when number is double clarity => value with { FieldClarity = Math.Clamp(clarity, 0, 1) },
                _ => value
            };
        }
        return value;
    }

    public override void Write(Utf8JsonWriter writer, HomeTuning value, JsonSerializerOptions options)
    {
        value ??= new HomeTuning();
        writer.WriteStartObject();
        writer.WriteNumber("intensity", value.Intensity);
        writer.WriteString("solid", value.Solid);
        writer.WriteString("gradientA", value.GradientA);
        writer.WriteString("gradientB", value.GradientB);
        writer.WriteNumber("angle", value.Angle);
        writer.WriteString("fieldPosition", value.FieldPosition.ToString().ToLowerInvariant());
        writer.WriteString("fieldSize", value.FieldSize.ToString().ToLowerInvariant());
        writer.WriteNumber("fieldClarity", value.FieldClarity);
        writer.WriteEndObject();
    }
}

public readonly record struct HomeField(double Width, double Top, double Height, double Scale)
{
    public double Bottom => Top + Height;
}

public static class HomeBackground
{
    public const double ChromeTint = .55;

    public static HomeTheme Effective(Preferences prefs, bool imageReadable)
    {
        if (prefs.HomeTheme is { } theme)
            return theme == HomeTheme.Image && !imageReadable || !Enum.IsDefined(theme) ? HomeTheme.Off : theme;

        // A pre-theme Windows profile could have both a colour and a local
        // picture. If the picture moved, that colour is still the fallback.
        if (imageReadable) return HomeTheme.Image;
        if (string.IsNullOrWhiteSpace(prefs.HomeColor)) return HomeTheme.Off;
        return prefs.HomeColor.Contains(',') ? HomeTheme.Gradient : HomeTheme.Solid;
    }

    public static bool BehindChrome(Preferences prefs, bool painted, bool blank, bool split) =>
        prefs.HomeThemeBehindSidebar && painted && blank && !split;

    public static HomeField Field(double width, double height, HomeTuning? tuning, bool high)
    {
        var scale = high ? 1 : tuning?.Scale ?? 1;
        var fieldHeight = Omnibox.FieldHeight * scale;
        var top = high || tuning?.FieldPosition == FieldPosition.Upper ? height * .24 : (height - 60 - fieldHeight) / 2;
        return new HomeField(Omnibox.Width(width, scale), Math.Max(0, top), fieldHeight, scale);
    }

    public static (byte Red, byte Green, byte Blue) Channels(string hex, bool dark)
    {
        var digits = hex.AsSpan();
        if (digits.StartsWith("#")) digits = digits[1..];
        if (digits.Length != 6 || !uint.TryParse(digits, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var rgb))
            rgb = 0x878787;
        byte Channel(int shift) => (byte)Math.Round(((rgb >> shift) & 255) * (dark ? .42 : 1));
        return (Channel(16), Channel(8), Channel(0));
    }
}
