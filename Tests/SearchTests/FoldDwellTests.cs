using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FoldDwellTests
{
    [Fact]
    public void AScreenBesideKeepsTheBand()
    {
        Fold.Display main = new(0, 0, 1512, 982);
        Fold.Display left = new(-1920, -98, 0, 982);
        Fold.Display right = new(1512, 0, 4072, 1440);
        Fold.Display above = new(0, 982, 1920, 2062);
        Fold.Display shortOne = new(-1280, 400, 0, 1120);
        Fold.Display window = new(0, 100, 1200, 900);
        Fold.Display rightWindow = new(312, 100, 1512, 900);
        Assert.Equal(Fold.ScreenEdge, Fold.HiddenZone(window, main, [main], false, 500));
        Assert.Equal(Fold.HiddenEdge, Fold.HiddenZone(window, main, [main, left], false, 500));
        Assert.Equal(Fold.ScreenEdge, Fold.HiddenZone(window, main, [main, right, above], false, 500));
        Assert.Equal(Fold.ScreenEdge, Fold.HiddenZone(rightWindow, main, [main, left], true, 500));
        Assert.Equal(Fold.HiddenEdge, Fold.HiddenZone(rightWindow, main, [main, right], true, 500));
        Assert.Equal(Fold.HiddenEdge, Fold.HiddenZone(window, main, [main, shortOne], false, 600));
        Assert.Equal(Fold.ScreenEdge, Fold.HiddenZone(window, main, [main, shortOne], false, 200));
        Assert.Equal(Fold.HiddenEdge, Fold.HiddenZone(window with { Left = 40 }, main, [main], false, 500));
        Assert.Equal(Fold.HiddenEdge, Fold.HiddenZone(window, null, [], false, 500));
    }

    [Fact]
    public void OpenIconsStayOpenAcrossTheTitles()
    {
        Assert.True(Fold.IconsOpen(false, true, 12, 240, 0, false));
        Assert.False(Fold.IconsOpen(false, true, 200, 240, 0, false));
        Assert.False(Fold.IconsOpen(false, true, 12, 240, 1, false));
        Assert.True(Fold.IconsOpen(true, true, 200, 240, 0, false));
        Assert.False(Fold.IconsOpen(true, true, 260, 240, 0, false));
        Assert.False(Fold.IconsOpen(true, false, 100, 240, 0, false));
        Assert.True(Fold.IconsOpen(true, false, 400, 240, 0, true));
    }

    [Fact]
    public void StripAndHiddenColumnWaitFiftyMilliseconds() => Assert.Equal(50, Fold.DwellMilliseconds);

    [Theory]
    [InlineData(true, true, false, false, 260)]
    [InlineData(false, true, false, false, 220)]
    [InlineData(true, true, false, true, 200)]
    [InlineData(false, true, true, true, 0)]
    [InlineData(true, false, false, false, 0)]
    public void ColumnTiming(bool opening, bool slides, bool instant, bool system, int milliseconds) =>
        Assert.Equal(milliseconds, Fold.Duration(opening, slides, instant, system).TotalMilliseconds);

    [Fact]
    public void FoldedCardFollowsThePageAndEdgeToEdgeOverride()
    {
        Assert.True(Fold.Floats(true, false, true, true, false));
        Assert.True(Fold.Floats(true, false, false, true, true));
        Assert.False(Fold.Floats(true, true, true, true, true));
        Assert.False(Fold.Floats(true, false, false, false, true));
        Assert.False(Fold.Floats(false, false, true, true, true));
    }
}
