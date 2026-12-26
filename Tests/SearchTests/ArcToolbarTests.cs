using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ArcToolbarTests
{
    [Theory]
    [InlineData(.05, .07, .09, true)]
    [InlineData(1, 1, 1, false)]
    [InlineData(.5, .5, .5, false)]
    [InlineData(.47, .47, .47, false)]
    [InlineData(.44, .44, .44, true)]
    [InlineData(.8, 0, 0, true)]
    [InlineData(1, .8, 0, false)]
    public void InkUsesTheHigherContrast(double r, double g, double b, bool dark) =>
        Assert.Equal(dark, PageTint.Dark(r, g, b));

    [Fact]
    public void TranslucentInkDependsOnGround()
    {
        Assert.False(PageTint.Dark(0, 0, 0, .2, 1));
        Assert.True(PageTint.Dark(0, 0, 0, .2, PageTint.DarkGround));
        Assert.True(PageTint.Dark(1, 1, 1, 0, PageTint.DarkGround));
        Assert.False(PageTint.Dark(1, 1, 1, 0, 1));
    }

    [Fact]
    public void SmallWhiteLogoDoesNotDetermineThePageColour()
    {
        var strip = new byte[40 * 2 * 4];
        for (var i = 0; i < 80; i++)
        {
            if (i % 40 < 6) Array.Fill(strip, (byte)255, i * 4, 3);
            strip[i * 4 + 3] = 255;
        }
        Assert.Equal(0, PageTint.CommonColor(strip));
        Assert.Null(PageTint.CommonColor([1, 2, 3]));
        Assert.Null(PageTint.CommonColor([1, 2, 3, 10, 4, 5, 6, 250]));
        Assert.Equal(0x030201, PageTint.CommonColor([1, 2, 3, 255, 0, 0, 0, 0, 0, 0, 0, 1]));
    }
}
