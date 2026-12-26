using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FoldDwellTests
{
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
