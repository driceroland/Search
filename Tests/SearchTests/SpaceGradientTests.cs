using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpaceGradientTests
{
    private static readonly string[] Extremes = ["#000000", "#FFFFFF", "#FF0000", "#00FF00", "#0000FF", "#FFFF00", "#00FFFF", "#FF00FF"];

    [Fact]
    public void OldSpacesStaySubtleAndTheSavedLookSurvivesSnapshots()
    {
        var old = JsonSerializer.Deserialize<Workspace>("""{"Name":"Work","Color":"#4285F5"}""")!;
        Assert.Null(old.Gradient);
        Assert.Equal(SpaceStrength.Subtle, old.Strength);
        Assert.DoesNotContain("Gradient", JsonSerializer.Serialize(old));
        Assert.DoesNotContain("Strength", JsonSerializer.Serialize(old));
        old.Gradient = SpaceGradient.Presets["Dusk"] with { Angle = 225, Grain = true };
        old.Strength = SpaceStrength.Bold;
        var copy = JsonSerializer.Deserialize<Workspace>(JsonSerializer.Serialize(old.Snapshot()))!;
        Assert.Equal("#4285F5", copy.Color);
        Assert.Equal(SpaceStrength.Bold, copy.Strength);
        Assert.Equal("Dusk", copy.Gradient!.Name);
        Assert.True(copy.Gradient.Grain);
        Assert.Equal(225, copy.Gradient.Angle);
    }

    [Theory]
    [InlineData("""{"Name":"Work","Gradient":123,"Strength":{}}""")]
    [InlineData("""{"Name":"Work","Gradient":{"Colours":"bad"},"Strength":"future"}""")]
    [InlineData("""{"Name":"Work","Gradient":{"Colours":["ff0000","bad",false]},"Strength":99}""")]
    public void ACorruptGradientOrStrengthNeverCostsTheList(string data)
    {
        var spaces = JsonSerializer.Deserialize<Workspace[]>("[" + data + ",{}]")!;
        Assert.Equal(2, spaces.Length);
        Assert.Equal("Work", spaces[0].Name);
        Assert.Null(spaces[0].Gradient);
        Assert.Equal(SpaceStrength.Subtle, spaces[0].Strength);
    }

    [Fact]
    public void MissingFieldsUseDefaultsAndOnlyTheFirstThreeUsableColorsAreDrawn()
    {
        var saved = JsonSerializer.Deserialize<Workspace>("""
            {"Gradient":{"Colours":["#4285F5","oops","f59e33","#9E66E6","#000000"]}}
            """)!;
        Assert.Equal(["#4285F5", "#F59E33", "#9E66E6"], saved.Gradient!.Colours);
        Assert.Equal(135, saved.Gradient.Angle);
        Assert.False(saved.Gradient.Grain);
        Assert.Equal(135, SpaceGradient.From(["ffffff", "000000"], double.NaN)!.Angle);
        Assert.Null(SpaceGradient.From(["#000000", "#12"]));
    }

    [Fact]
    public void OklabRoundTripsAndEveryColorIsHeldToTheWashBand()
    {
        foreach (var hex in Extremes.Concat(SpaceGradient.Swatches.Values).Append("#7F7F7F").Append("#4285F5"))
        {
            var lab = OKLab.Parse(hex)!.Value;
            Assert.Equal(hex, lab.Hex());
            Assert.InRange(lab.Held.L, .56, .8);
            Assert.InRange(lab.Held.Chroma, 0, .200000001);
        }
        Assert.Null(OKLab.Parse("#12345"));
        Assert.Null(OKLab.Parse("#GGGGGG"));
        Assert.Equal(1, OKLab.Parse("ffffff")!.Value.L, 4);
        Assert.Equal(0, OKLab.Parse("#000000")!.Value.L, 4);
    }

    [Fact]
    public void TheMiddleIsNoGrayerThanTheEnds()
    {
        var ends = new SpaceGradient(["#4285F5", "#F59E33"]).Drawn;
        Assert.Equal(ends[0].Hex(), OKLab.Along(ends, 0).Hex());
        Assert.Equal(ends[1].Hex(), OKLab.Along(ends, 1).Hex());
        var middle = OKLab.Along(ends, .5);
        Assert.True(middle.Chroma >= ends.Min(colour => colour.Chroma) * .99);
        var plain = new OKLab(middle.L, ends.Average(c => c.A), ends.Average(c => c.B));
        Assert.True(plain.Chroma < middle.Chroma * .5);
        for (var i = 0; i <= 20; i++)
            Assert.Equal(ends[0].L + (ends[1].L - ends[0].L) * i / 20, OKLab.Along(ends, i / 20d).L, 9);
    }

    [Fact]
    public void AllPresetsHaveEvenCloseStops()
    {
        Assert.Equal(14, SpaceGradient.Swatches.Count);
        Assert.Equal(["Sunrise", "Lagoon", "Orchard", "Dusk", "Glacier", "Ember"], SpaceGradient.Presets.Keys);
        Assert.Equal("Lagoon", SpaceGradient.Starting(0).Name);
        Assert.Equal("Ember", SpaceGradient.Starting(4).Name);
        foreach (var (name, preset) in SpaceGradient.Presets)
        {
            Assert.Equal(name, preset.Name);
            var stops = preset.Stops().ToArray();
            Assert.Equal(24, stops.Length);
            for (var i = 0; i < stops.Length; i++)
            {
                Assert.Equal(i / 23d, stops[i].Offset);
                if (i == 0) continue;
                var a = stops[i - 1].Colour;
                var b = stops[i].Colour;
                Assert.True(Math.Sqrt(Math.Pow(a.L - b.L, 2) + Math.Pow(a.A - b.A, 2) + Math.Pow(a.B - b.B, 2)) < .03, name);
            }
        }
    }

    [Theory]
    [InlineData(false, .07, .18, .30, .86)]
    [InlineData(true, .11, .22, .40, .72)]
    public void TheStrengthsKeepTheChromeInItsLightOrDarkBand(bool dark, double subtle, double rich, double vivid, double bold)
    {
        Assert.Equal([subtle, rich, vivid, bold], Enum.GetValues<SpaceStrength>().Select(strength => strength.Opacity(dark)));
        foreach (var hex in Extremes.Concat(SpaceGradient.Swatches.Values))
        {
            var lab = OKLab.Parse(hex)!.Value.Held;
            Assert.Equal(lab, SpaceStrength.Subtle.Tone(lab, dark));
            var vividTone = SpaceStrength.Vivid.Tone(lab, dark);
            Assert.InRange(vividTone.L, dark ? .48 : .62, dark ? .58 : 1);
            Assert.True(vividTone.Chroma >= lab.Chroma - 1e-9);
            Assert.InRange(SpaceStrength.Rich.Tone(lab, dark).L, 0, dark ? .72 : 1);
            Assert.InRange(SpaceStrength.Bold.Tone(lab, dark).L, dark ? .40 : .66, dark ? .52 : .82);
            foreach (var strength in Enum.GetValues<SpaceStrength>())
            {
                var (r, g, b) = strength.Tone(lab, dark).Srgb();
                var alpha = strength.Opacity(dark);
                double Blend(byte channel) => (channel * alpha + (dark ? 28 : 244) * (1 - alpha)) / 255;
                static double Linear(double c) => c <= .04045 ? c / 12.92 : Math.Pow((c + .055) / 1.055, 2.4);
                var light = .2126 * Linear(Blend(r)) + .7152 * Linear(Blend(g)) + .0722 * Linear(Blend(b));
                var ink = Linear((dark ? 237d : 23d) / 255);
                var ratio = (Math.Max(light, ink) + .05) / (Math.Min(light, ink) + .05);
                Assert.True(ratio >= 4.5, $"{strength} {hex} {ratio}");
            }
        }
    }

    [Fact]
    public void PointsUseCssAnglesAndSpanTheWindow()
    {
        var down = new SpaceGradient(["#4285F5", "#F59E33"], 180);
        var points = down.Points(1000, 600);
        Assert.Equal(500, points.X1, 8);
        Assert.Equal(0, points.Y1, 8);
        Assert.Equal(600, points.Y2, 8);
        var right = (down with { Angle = 90 }).Points(1000, 600);
        Assert.Equal(4, right.X2 / 250, 8);
        Assert.Equal(-1.0 / 3, (right.X1 - 250) / 750, 8);
        var (x, y, endX, endY) = (down with { Angle = 135 }).Points(1000, 600);
        Assert.Equal(1000, x + endX, 8);
        Assert.Equal(600, y + endY, 8);
        Assert.Equal(0, x * (endX - x) + y * (endY - y), 8);
    }
}
