using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FoldScreenTests
{
    [Fact]
    public void AgainstTheScreenEdge()
    {
        Assert.True(Fold.AgainstScreenEdge(0, 600, 0, 1920, false));
        Assert.False(Fold.AgainstScreenEdge(0, 600, 0, 1920, true));
        Assert.False(Fold.AgainstScreenEdge(400, 1000, 0, 1920, false));
        Assert.True(Fold.AgainstScreenEdge(-1920, -1320, -1920, 0, false));
        Assert.True(Fold.AgainstScreenEdge(-600, 0, -1920, 0, true));
    }

    [Fact]
    public void CrossingAMonitorBoundaryDoesNotOpenTheBarOnTheOtherMonitor()
    {
        var bounds = new Fold.Bounds(1200, 800);
        var last = new Fold.Pointer(180, 400);
        Assert.True(Fold.Reveal(last, new(5, 400), bounds, false, true));
        Assert.False(Fold.Reveal(last, new(6, 400), bounds, false, true));
        Assert.False(Fold.Reveal(last, new(-90, 410), bounds, false, true));
        Assert.True(Fold.Reveal(last, new(-90, 410), bounds, false, false));
        Assert.True(Fold.Reveal(null, new(1210, 410), bounds, true, false));
    }
}
