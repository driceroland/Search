using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class InspectorDockTests
{
    [Theory]
    [InlineData(InspectorDock.Right, 1000, 720, 400)]
    [InlineData(InspectorDock.Left, 700, 900, 400)]
    [InlineData(InspectorDock.Bottom, 1000, 720, 260)]
    [InlineData(InspectorDock.Bottom, 1000, 300, 180)]
    [InlineData(InspectorDock.Right, 330, 700, 210)]
    [InlineData(InspectorDock.Left, 110, 700, 0)]
    public void DockReservesRoomAlongOnlyItsOwnAxis(InspectorDock dock, double width, double height, double expected)
    {
        var space = dock == InspectorDock.Bottom ? height : width;
        Assert.Equal(expected, InspectorLayout.Extent(dock, space, InspectorLayout.DefaultExtent(dock)));
    }

    [Theory]
    [InlineData(InspectorDock.Right, -12)]
    [InlineData(InspectorDock.Left, 12)]
    [InlineData(InspectorDock.Bottom, -20)]
    public void DragGrowsTowardThePage(InspectorDock dock, double expected) =>
        Assert.Equal(expected, InspectorLayout.Drag(dock, 12, 20));
}
