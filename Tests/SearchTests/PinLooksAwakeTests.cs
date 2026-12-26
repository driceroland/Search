using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinLooksAwakeTests
{
    [Fact]
    public void WaitingPinsLookAwakeByDefault()
    {
        var prefs = new Preferences();
        Assert.False(prefs.DimWaitingPins);
        Assert.False(PinIconHome.LooksAsleep(true, true, true, prefs.DimWaitingPins));
        prefs.DimWaitingPins = true;
        Assert.True(PinIconHome.LooksAsleep(true, true, true, prefs.DimWaitingPins));
        Assert.False(PinIconHome.LooksAsleep(false, true, false, true));
        Assert.True(PinIconHome.LooksAsleep(true, false, true, false));
        Assert.True(PinIconHome.LooksAsleep(true, true, false, false));
    }
}
