using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ReaderControlsTests
{
    [Theory]
    [InlineData(12, false, 12)]
    [InlineData(32, true, 32)]
    [InlineData(12.5, false, 12)]
    [InlineData(31.5, true, 32)]
    [InlineData(19.25, false, 18.25)]
    [InlineData(19.25, true, 20.25)]
    [InlineData(-2, true, 13)]
    [InlineData(40, false, 31)]
    [InlineData(double.NaN, true, 19)]
    [InlineData(double.PositiveInfinity, false, 17)]
    public void TextStepsUseTheDisplayedSize(double preferred, bool larger, double expected) =>
        Assert.Equal(expected, Reader.StepTextSize(preferred, larger));

    [Fact]
    public void TurningOffAppearanceMatchingKeepsTheSavedChoiceAndTextSize()
    {
        var saved = new Preferences { ReaderFollowsLook = false, ReaderLook = Look.Dark, ReaderFontSize = 21.25 };
        var prefs = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(saved))!;
        Assert.Equal(Look.Light, prefs.ArticleLook);
        Assert.Equal(21.25, Reader.TextSize(prefs.ReaderFontSize));
        prefs.ReaderFollowsLook = true;
        Assert.Equal(Look.Dark, prefs.ArticleLook);
        prefs.ReaderLook = (Look)42;
        Assert.Equal(Look.System, prefs.ArticleLook);
    }
}
