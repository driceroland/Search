using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpaceWheelTests
{
    private static long[] Run(double delta, int count, double interval, bool notched, bool pen = false)
    {
        var wheel = new WheelSteps();
        return Enumerable.Range(0, count).Select(i => wheel.feed(delta, notched, pen, 100 + i * interval))
            .Where(n => n != 0).ToArray();
    }

    [Fact]
    public void SteadyAndAcceleratedNotchesTakeOneStepAndFastSpinsArePaced()
    {
        Assert.Equal([1L, 1, 1, 1, 1], Run(-1, 5, .1, true));
        Assert.Equal([-1L, -1, -1], Run(1, 3, .15, true));
        Assert.Equal([1L, 1], Run(-.1, 2, .2, true));
        var wheel = new WheelSteps();
        foreach (var (amount, time) in new[] { (-1d, 0d), (-3, .06), (-7.5, .12), (-12, .18), (1, .3), (1, .4) })
            Assert.Equal(-Math.Sign(amount), wheel.feed(amount, true, false, time));
        var spin = Run(-1, 40, .01, true);
        Assert.All(spin, step => Assert.Equal(1, step));
        Assert.InRange(spin.Length, 8, (int)(.4 / WheelSteps.pace) + 1);
        Assert.Equal([1L, 1, 1], Run(-1, 3, 5, true));
    }

    [Fact]
    public void SmoothWheelsAccumulateAndResetAfterAReversalOrRest()
    {
        Assert.Equal([1L], Run(-6, 6, .008, false));
        Assert.Equal([1L, 1, 1], Run(-6, 18, .008, false));
        Assert.Equal([-1L, -1, -1], Run(6, 18, .008, false));
        Assert.Empty(Run(-4, 5, .008, false));
        Assert.Equal([1L], Run(-200, 1, .008, false));
        var wheel = new WheelSteps();
        Assert.Equal(0, wheel.feed(-20, false, false, 0));
        Assert.Equal(0, wheel.feed(2, false, false, .01));
        Assert.Equal(0, wheel.feed(-20, false, false, .02));
        Assert.Equal(1, wheel.feed(-20, false, false, .03));
        Assert.Equal(0, wheel.feed(-20, false, false, 1));
    }

    [Fact]
    public void PenAndMouseDirectionsFollowTheirAxes()
    {
        Assert.Equal([1L], Run(-2, 60, .016, true, true));
        Assert.Equal([1L, 1], Run(-2, 2, 3, true, true));
        var wheel = new WheelSteps();
        Assert.Equal(0, wheel.feed(-10, false, true, 100));
        Assert.Equal(1, wheel.feed(-25, false, true, 100.02));
        Assert.Equal(1, WheelSteps.along(-1, 0, true, false));
        Assert.Equal(-1, WheelSteps.along(-1, 0, true, true));
        foreach (var pen in new[] { true, false })
        {
            Assert.Equal(-1, WheelSteps.along(0, -1, false, pen));
            Assert.Equal(0, WheelSteps.along(2, 5, true, pen));
        }
        Assert.False(WheelSteps.isWheel(true, true, false));
        Assert.False(WheelSteps.isWheel(true, false, true));
        Assert.True(WheelSteps.isWheel(false, false, false));
        Assert.True(WheelSteps.isWheel(true, false, false));
    }
}
