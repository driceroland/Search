using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class IconBackdropTests
{
    [Theory]
    [InlineData(255, 255, 255, IconBackdrop.Plate.Dark, null)]
    [InlineData(255, 237, 77, IconBackdrop.Plate.Dark, null)]
    [InlineData(0, 0, 0, null, IconBackdrop.Plate.Light)]
    [InlineData(13, 18, 51, null, IconBackdrop.Plate.Light)]
    [InlineData(217, 26, 26, null, null)]
    [InlineData(26, 89, 230, null, null)]
    public void WhichIconsGetAPlate(byte r, byte g, byte b, IconBackdrop.Plate? light, IconBackdrop.Plate? dark)
    {
        var shade = IconBackdrop.Measure([b, g, r, 255, 0, 0, 0, 0]);
        Assert.Equal(light, IconBackdrop.Kind(shade, false));
        Assert.Equal(dark, IconBackdrop.Kind(shade, true));
        Assert.Null(IconBackdrop.Kind(IconBackdrop.Measure([b, g, r, 255]), false));
    }

    [Fact]
    public void InvalidOrTransparentImagesHaveNoOutline()
    {
        Assert.Null(IconBackdrop.Measure([1, 2, 3]));
        Assert.Null(IconBackdrop.Measure([0, 0, 0, 0]));
        Assert.Null(IconBackdrop.MeshGradient([0, 0, 0, 0], 1, 1));
        Assert.Null(IconBackdrop.MeshGradient([], int.MaxValue, int.MaxValue));
    }
}
