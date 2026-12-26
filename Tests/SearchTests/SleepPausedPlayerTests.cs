using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SleepPausedPlayerTests
{
    private static readonly DateTimeOffset Now = DateTimeOffset.UnixEpoch;
    private static readonly DateTimeOffset Touched = Now.AddMinutes(-40);
    private static readonly TimeSpan Normal = TimeSpan.FromMinutes(30);

    [Fact]
    public void QuietPageSleepsAfterTheWait() => Assert.True(Player.LeftLongEnough(Touched, null, Now, Normal));

    [Theory]
    [InlineData(30)]
    [InlineData(10)]
    public void PausedPlayerWaitsLonger(int wait) =>
        Assert.False(Player.LeftLongEnough(Touched, Now.AddMinutes(-35), Now, TimeSpan.FromMinutes(wait)));

    [Fact]
    public void PausedPlayerSleepsAfterTwoHours() =>
        Assert.True(Player.LeftLongEnough(Touched, Now.AddMinutes(-121), Now, Normal));

    [Fact]
    public void MemoryPressureDoesNotWait() =>
        Assert.True(Player.LeftLongEnough(Touched, Now.AddMinutes(-1), Now, TimeSpan.FromMinutes(5), true));

    [Fact]
    public void StillNeedsTimeSinceTheLastVisit() =>
        Assert.False(Player.LeftLongEnough(Now, Now.AddHours(-3), Now, Normal));
}
