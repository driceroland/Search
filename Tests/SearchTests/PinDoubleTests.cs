using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinDoubleTests
{
    [Theory]
    [InlineData(2, true, true, true, true)]
    [InlineData(2, true, true, false, false)]
    [InlineData(2, true, false, true, true)]
    [InlineData(2, true, false, false, true)]
    [InlineData(1, true, false, true, false)]
    [InlineData(3, true, false, true, false)]
    [InlineData(2, false, false, true, false)]
    public void OnlyTheSecondPressCanGoHomeOrEditTheLetter(int clicks, bool live, bool opened, bool away, bool expected) =>
        Assert.Equal(expected, PinIconHome.GoesHome(clicks, live, opened, away));
}
