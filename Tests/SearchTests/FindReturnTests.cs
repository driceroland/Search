using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FindReturnTests
{
    [Fact]
    public void ShiftReturnGoesBack()
    {
        Assert.True(FindBar.Forward(false));
        Assert.False(FindBar.Forward(true));
        Assert.True(FindBar.Forward(null));
    }

    [Theory]
    [InlineData(0, true, 40)]
    [InlineData(190, true, 110)]
    [InlineData(289, true, 160)]
    [InlineData(290, false, 160)]
    [InlineData(1000, false, 160)]
    public void NarrowPanesKeepTheFieldAndHideTheStepButtons(double width, bool narrow, double field)
    {
        Assert.Equal(narrow, FindBar.Narrow(width));
        Assert.Equal(field, FindBar.FieldWidth(width));
    }
}
