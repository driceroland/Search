using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HomeFieldTuningTests
{
    [Fact]
    public void MissingAndUnknownOptionsKeepOtherSettings()
    {
        var older = JsonSerializer.Deserialize<HomeTuning>("""{"intensity":0.5}""")!;
        Assert.Equal(new HomeTuning { Intensity = .5 }, older);
        var newer = JsonSerializer.Deserialize<HomeTuning>("""
            {"fieldSize":"extraLarge","fieldPosition":"upper","fieldClarity":0.4,"solid":"#FFFFFF"}
            """)!;
        Assert.Equal(FieldSize.Medium, newer.FieldSize);
        Assert.Equal(FieldPosition.Upper, newer.FieldPosition);
        Assert.Equal(.4, newer.FieldClarity);
        Assert.Equal("#FFFFFF", newer.Solid);
    }

    [Fact]
    public void TuningRoundTripsWithTheProfile()
    {
        var t = new HomeTuning { FieldPosition = FieldPosition.Upper, FieldSize = FieldSize.Large, FieldClarity = .4 };
        var prefs = new Preferences { HomeTheme = HomeTheme.Gradient, HomeTuning = t.Apply(GradientPreset.Mint) };
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.Equal(prefs.HomeTheme, restored.HomeTheme);
        Assert.Equal(prefs.HomeTuning, restored.HomeTuning);
        Assert.Equal("#DDF0DC", restored.HomeTuning.GradientA);
        Assert.Equal(140, restored.HomeTuning.Angle);
    }

    [Theory]
    [InlineData(FieldSize.Small, .85)]
    [InlineData(FieldSize.Medium, 1)]
    [InlineData(FieldSize.Large, 1.25)]
    public void FieldSizeScales(FieldSize size, double scale) => Assert.Equal(scale, new HomeTuning { FieldSize = size }.Scale);

    [Theory]
    [InlineData(500)]
    [InlineData(800)]
    public void LayoutMatchesTheRestingFieldAndItsEditor(double width)
    {
        var usual = HomeBackground.Field(width, 600, new(), false);
        Assert.Equal(Math.Min(560, width - 28), usual.Width);
        Assert.Equal(295, usual.Bottom);
        var t = new HomeTuning { FieldPosition = FieldPosition.Upper, FieldSize = FieldSize.Large };
        var upper = HomeBackground.Field(width, 600, t, false);
        Assert.Equal(Math.Min(700, width - 28), upper.Width);
        Assert.Equal(144, upper.Top);
        Assert.Equal(206.5, upper.Bottom);
        Assert.Equal(50, HomeBackground.Field(width, 600, t, true).Height);
    }
}
