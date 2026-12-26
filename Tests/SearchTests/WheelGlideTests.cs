using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class WheelGlideTests
{
    [Fact]
    public void OnlyPlainMouseNotchesGlide()
    {
        static WheelGlide.Delta? Travel(int delta = -120, int lines = 3, bool on = true, bool precise = false,
            bool modifier = false, bool shift = false, bool reduced = false) =>
            WheelGlide.Travel(delta, lines, on, precise, modifier, shift, reduced);

        Assert.Equal(new WheelGlide.Delta(0, 120), Travel());
        Assert.Equal(new WheelGlide.Delta(-40, 0), Travel(120, 1, shift: true));
        Assert.Null(Travel(on: false));
        Assert.Null(Travel(precise: true));
        Assert.Null(Travel(modifier: true));
        Assert.Null(Travel(reduced: true));
        Assert.Null(Travel(delta: 60));
        Assert.Null(Travel(delta: 0));
        Assert.Null(Travel(lines: -1));
        Assert.Null(Travel(lines: 0));
    }

    [Fact]
    public void ThreeNotchesGlideInSmallMonotonicStepsToTheSameDestination()
    {
        var spring = new WheelGlide.Spring();
        var emitted = new List<int>();
        for (var notch = 0; notch < 3; notch++)
        {
            spring.Add(new(0, 40));
            for (var frame = 0; frame < 30; frame++)
            {
                var step = spring.Step(1.0 / 120);
                Assert.Equal(0, step.X);
                if (step.Y != 0) emitted.Add(step.Y);
            }
        }
        foreach (var frame in Finish(spring)) if (frame.Y != 0) emitted.Add(frame.Y);
        Assert.True(emitted.Count >= 18);
        Assert.All(emitted, value => Assert.InRange(value, 1, 16));
        Assert.Equal(120, emitted.Sum());
    }

    [Fact]
    public void RapidNotchesAccumulateAndAxisReversalDropsThePreviousTail()
    {
        var spring = new WheelGlide.Spring();
        var total = 0;
        for (var i = 0; i < 5; i++)
        {
            spring.Add(new(0, 40));
            total += spring.Step(.03).Y;
        }
        Assert.Equal(200, total + Finish(spring).Sum(step => step.Y));

        spring.Add(new(80, 120));
        var first = spring.Step(.03);
        spring.Add(new(0, -40));
        var rest = Finish(spring);
        Assert.Equal(80, first.X + rest.Sum(step => step.X));
        Assert.Equal(-40, rest.Sum(step => step.Y));
        Assert.All(rest, step => Assert.True(step.Y <= 0));
    }

    [Fact]
    public void LongFramesCannotDumpAWholeNotchAtOnce()
    {
        var spring = new WheelGlide.Spring();
        spring.Add(new(0, 40));
        var first = spring.Step(2);
        Assert.InRange(first.Y, 1, 16);
        Assert.False(first.Settled);
        Assert.Equal(40, first.Y + Finish(spring).Sum(step => step.Y));
    }

    private static List<WheelGlide.Frame> Finish(WheelGlide.Spring spring)
    {
        var frames = new List<WheelGlide.Frame>();
        do
        {
            Assert.True(frames.Count < 120, "An idle spring must finish.");
            frames.Add(spring.Step(1.0 / 120));
        }
        while (!frames[^1].Settled);
        return frames;
    }
}
