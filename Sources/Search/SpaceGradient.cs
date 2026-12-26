using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public enum SpaceStrength { Subtle, Rich, Vivid, Bold }

public static class SpaceWash
{
    public static double Opacity(this SpaceStrength strength, bool dark) => strength switch
    {
        SpaceStrength.Rich => dark ? .22 : .18,
        SpaceStrength.Vivid => dark ? .40 : .30,
        SpaceStrength.Bold => dark ? .72 : .86,
        _ => dark ? .11 : .07,
    };

    public static double GrainOpacity(this SpaceStrength strength, bool dark) =>
        (dark ? .04 : .035) * (1 + (int)strength * .25);

    public static OKLab Tone(this SpaceStrength strength, OKLab colour, bool dark)
    {
        var (boost, low, high) = strength switch
        {
            SpaceStrength.Rich => (1.15, 0, dark ? .72 : 1),
            SpaceStrength.Vivid => (1.30, dark ? .48 : .62, dark ? .58 : 1),
            SpaceStrength.Bold => (1.60, dark ? .40 : .66, dark ? .52 : .82),
            _ => (1.0, 0.0, 1.0),
        };
        var chroma = colour.Chroma;
        var target = Math.Min(chroma * boost, Math.Max(chroma, .2));
        return colour.WithChroma(target) with { L = Math.Clamp(colour.L, low, high) };
    }
}

public readonly record struct OKLab(double L, double A, double B)
{
    public double Chroma => Math.Sqrt(A * A + B * B);
    public OKLab Held => WithChroma(Math.Min(Chroma, .2)) with { L = Math.Clamp(L, .56, .8) };

    public static OKLab Polar(double lightness, double chroma, double hue) =>
        new(lightness, chroma * Math.Cos(hue * Math.PI / 180), chroma * Math.Sin(hue * Math.PI / 180));

    public static OKLab? Parse(string? hex)
    {
        var text = hex.AsSpan().Trim();
        if (text.StartsWith("#")) text = text[1..];
        if (text.Length != 6 || !int.TryParse(text, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var value)) return null;
        return FromSrgb((value >> 16) / 255.0, (value >> 8 & 255) / 255.0, (value & 255) / 255.0);
    }

    public static OKLab FromSrgb(double red, double green, double blue)
    {
        static double Linear(double c) => c <= .04045 ? c / 12.92 : Math.Pow((c + .055) / 1.055, 2.4);
        var r = Linear(red);
        var g = Linear(green);
        var b = Linear(blue);
        var l = Math.Cbrt(.4122214708 * r + .5363325363 * g + .0514459929 * b);
        var m = Math.Cbrt(.2119034982 * r + .6806995451 * g + .1073969566 * b);
        var s = Math.Cbrt(.0883024619 * r + .2817188376 * g + .6299787005 * b);
        return new(.2104542553 * l + .793617785 * m - .0040720468 * s,
            1.9779984951 * l - 2.428592205 * m + .4505937099 * s,
            .0259040371 * l + .7827717662 * m - .808675766 * s);
    }

    public OKLab WithChroma(double target)
    {
        var scale = Chroma > 1e-9 ? target / Chroma : 1;
        return new(L, A * scale, B * scale);
    }

    private (double R, double G, double B) LinearRgb()
    {
        var l = Math.Pow(L + .3963377774 * A + .2158037573 * B, 3);
        var m = Math.Pow(L - .1055613458 * A - .0638541728 * B, 3);
        var s = Math.Pow(L - .0894841775 * A - 1.291485548 * B, 3);
        return (4.0767416621 * l - 3.3077115913 * m + .2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - .3413193965 * s,
            -.0041960863 * l - .7034186147 * m + 1.707614701 * s);
    }

    public (byte R, byte G, byte B) Srgb()
    {
        static bool InRange(double c) => c is >= -.000001 and <= 1.000001;
        static bool Fits((double R, double G, double B) rgb) => InRange(rgb.R) && InRange(rgb.G) && InRange(rgb.B);
        static byte Encode(double value)
        {
            var c = Math.Clamp(value, 0, 1);
            return (byte)Math.Round(255 * (c <= .0031308 ? 12.92 * c : 1.055 * Math.Pow(c, 1 / 2.4) - .055));
        }
        var rgb = LinearRgb();
        if (!Fits(rgb))
        {
            // Pull chroma back just far enough to keep the original lightness and hue.
            double low = 0, high = 1;
            for (var i = 0; i < 16; i++)
            {
                var mid = (low + high) / 2;
                if (Fits(new OKLab(L, A * mid, B * mid).LinearRgb())) low = mid;
                else high = mid;
            }
            rgb = new OKLab(L, A * low, B * low).LinearRgb();
        }
        return (Encode(rgb.R), Encode(rgb.G), Encode(rgb.B));
    }

    public string Hex()
    {
        var (r, g, b) = Srgb();
        return $"#{r:X2}{g:X2}{b:X2}";
    }

    public static OKLab Along(IReadOnlyList<OKLab> colours, double t)
    {
        if (colours.Count < 2) return colours.Count == 0 ? new(.7, 0, 0) : colours[0];
        var position = Math.Clamp(t, 0, 1) * (colours.Count - 1);
        var i = Math.Min((int)position, colours.Count - 2);
        var from = colours[i];
        var to = colours[i + 1];
        double Mix(double x, double y) => x + (y - x) * (position - i);
        var mixed = new OKLab(Mix(from.L, to.L), Mix(from.A, to.A), Mix(from.B, to.B));
        return mixed.Chroma > .0001 ? mixed.WithChroma(Mix(from.Chroma, to.Chroma)) : mixed;
    }
}

public sealed record SpaceGradient(IReadOnlyList<string> Colours, double Angle = 135, bool Grain = false)
{
    public static SpaceGradient? From(IEnumerable<string> colours, double angle = 135, bool grain = false)
    {
        var usable = colours.Select(OKLab.Parse).OfType<OKLab>().Take(3).Select(c => c.Hex()).ToArray();
        return usable.Length < 2 ? null : new(usable, double.IsFinite(angle) ? angle : 135, grain);
    }

    [JsonIgnore] public OKLab[] Drawn => Colours.Select(OKLab.Parse).OfType<OKLab>().Take(3).Select(c => c.Held).ToArray();
    [JsonIgnore] public string Name => Presets.FirstOrDefault(p => p.Value.Colours.SequenceEqual(Colours)).Key ?? "Custom gradient";

    public IEnumerable<(double Offset, OKLab Colour)> Stops(SpaceStrength strength = SpaceStrength.Subtle, bool dark = false, int count = 24)
    {
        var toned = Drawn.Select(c => strength.Tone(c, dark)).ToArray();
        if (toned.Length < 2 || count < 2) yield break;
        for (var index = 0; index < count; index++)
        {
            var t = (double)index / (count - 1);
            yield return (t, OKLab.Along(toned, t));
        }
    }

    public (double X1, double Y1, double X2, double Y2) Points(double width, double height)
    {
        var angle = (double.IsFinite(Angle) ? Angle % 360 : 135) * Math.PI / 180;
        var dx = Math.Sin(angle);
        var dy = -Math.Cos(angle);
        var length = Math.Abs(width * dx) + Math.Abs(height * dy);
        return ((width - dx * length) / 2, (height - dy * length) / 2,
            (width + dx * length) / 2, (height + dy * length) / 2);
    }

    public static readonly IReadOnlyDictionary<string, string> Swatches = new Dictionary<string, double>
    {
        ["Red"] = 25, ["Orange"] = 55, ["Amber"] = 85, ["Lime"] = 125, ["Green"] = 150,
        ["Teal"] = 185, ["Cyan"] = 215, ["Blue"] = 250, ["Indigo"] = 275, ["Violet"] = 300,
        ["Magenta"] = 330, ["Pink"] = 355, ["Graphite"] = 260, ["Sand"] = 75,
    }.ToDictionary(p => p.Key, p => p.Key switch
    {
        "Graphite" => OKLab.Polar(.62, .015, p.Value).Hex(),
        "Sand" => OKLab.Polar(.78, .045, p.Value).Hex(),
        _ => OKLab.Polar(.70, .14, p.Value).Hex(),
    });

    private static SpaceGradient Make(params string[] names) => new(names.Select(name => Swatches[name]).ToArray());
    public static readonly IReadOnlyDictionary<string, SpaceGradient> Presets = new Dictionary<string, SpaceGradient>
    {
        ["Sunrise"] = Make("Amber", "Pink"), ["Lagoon"] = Make("Teal", "Blue"),
        ["Orchard"] = Make("Lime", "Teal"), ["Dusk"] = Make("Indigo", "Magenta", "Orange"),
        ["Glacier"] = Make("Cyan", "Indigo"), ["Ember"] = Make("Red", "Amber"),
    };

    public static SpaceGradient Starting(int colour) => colour switch
    {
        1 => Make("Blue", "Violet"), 2 => Make("Green", "Teal"), 3 => Make("Orange", "Pink"),
        4 => Make("Red", "Amber"), 5 => Make("Violet", "Pink"), _ => Presets["Lagoon"],
    };
}

public sealed class SpaceStrengthConverter : JsonConverter<SpaceStrength>
{
    public override SpaceStrength Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        if (reader.TokenType == JsonTokenType.String &&
            Enum.TryParse<SpaceStrength>(reader.GetString(), true, out var result) && Enum.IsDefined(result)) return result;
        reader.Skip();
        return SpaceStrength.Subtle;
    }

    public override void Write(Utf8JsonWriter writer, SpaceStrength value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.ToString().ToLowerInvariant());
}

// Keep an unreadable optional gradient from invalidating the entire session.
public sealed class StoredGradientConverter : JsonConverter<SpaceGradient>
{
    public override SpaceGradient? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        using var document = JsonDocument.ParseValue(ref reader);
        var source = document.RootElement;
        if (source.ValueKind != JsonValueKind.Object || !source.TryGetProperty("Colours", out var colours)) return null;
        var angle = source.TryGetProperty("Angle", out var field) && field.ValueKind == JsonValueKind.Number &&
            field.TryGetDouble(out var number) ? number : 135;
        var grain = source.TryGetProperty("Grain", out field) && field.ValueKind == JsonValueKind.True;
        return SpaceGradient.From(ImportArc.Array(colours).Where(item => item.ValueKind == JsonValueKind.String)
            .Select(item => item.GetString()!), angle, grain);
    }

    public override void Write(Utf8JsonWriter writer, SpaceGradient value, JsonSerializerOptions options) =>
        JsonSerializer.Serialize(writer, value, options);
}

public static class SpacePalette
{
    private static readonly string[] Colours = ["", "#4285F5", "#33A873", "#F59E33", "#E65466", "#9E66E6"];
    public static readonly string[] Names = ["No color", "Blue", "Green", "Orange", "Red", "Violet"];

    public static string Colour(int index) => index >= 0 && index < Colours.Length ? Colours[index] : "";

    public static int Index(string colour)
    {
        var index = Array.FindIndex(Colours, item => item.Equals(colour, StringComparison.OrdinalIgnoreCase));
        return Math.Max(0, index);
    }
}
