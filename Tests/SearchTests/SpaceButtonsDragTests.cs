using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpaceButtonsDragTests
{
    [Theory]
    [InlineData(0, 0, 0)]
    [InlineData(0, 27, 0)]
    [InlineData(0, 29, 1)]
    [InlineData(0, 500, 3)]
    [InlineData(3, -29, 2)]
    [InlineData(3, -500, 0)]
    public void ButtonMovesOnlyAfterPassingTheNextCenter(int from, double travel, int expected) =>
        Assert.Equal(expected, SpaceButtons.Target(from, travel, [26, 26, 26, 26]));

    [Theory]
    [InlineData(20)]
    [InlineData(22)]
    [InlineData(26)]
    public void SqueezedButtonsUseTheirDrawnCentersInBothDirections(double width)
    {
        Workspace[] spaces = [new(), new(), new(), new(), new()];
        var sizes = SpaceButtons.Sizes(spaces, spaces[0].Id, false, spaces.ToDictionary(space => space.Id, _ => width));
        var across = 4 * (width + 2);
        Assert.Equal(3, SpaceButtons.Target(0, across - 1, sizes));
        Assert.Equal(4, SpaceButtons.Target(0, across + 1, sizes));
        Assert.Equal(0, SpaceButtons.Target(4, -across - 1, sizes));
        var dots = SpaceButtons.Sizes(spaces, spaces[0].Id, true, new Dictionary<Guid, double> { [spaces[0].Id] = 21 });
        Assert.Equal([21d, 14, 14, 14, 14], dots);
    }

    [Fact]
    public void DotCentersTakeNarrowerSteps()
    {
        double[] dots = [26, 14, 14, 14];
        Assert.Equal(0, SpaceButtons.Target(0, 21, dots));
        Assert.Equal(1, SpaceButtons.Target(0, 23, dots));
        Assert.Equal(1, SpaceButtons.Target(2, -17, dots));
    }

    [Fact]
    public void RoomForThePlusAfterTheSpaces()
    {
        Assert.Equal(2, SpaceButtons.Slots(true, 1));
        Assert.Equal(5, SpaceButtons.Slots(true, 4));
        Assert.Equal(0, SpaceButtons.Slots(false, 4));
        Assert.Equal(0, SpaceButtons.Slots(true, 0));
        Assert.Equal(4, SpaceButtons.Slots(true, 4, false));
        Assert.Equal(1, SpaceButtons.Slots(true, 1, false));
    }
}
