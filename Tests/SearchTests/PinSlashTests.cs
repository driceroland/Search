using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinSlashTests
{
    [Fact]
    public void OnlyRowsAwayFromHomeShowASlash()
    {
        const string home = "https://example.com/inbox";
        var tab = new Tab { Url = home + "/42" };
        Assert.False(new Preferences().PinSlash);
        Assert.False(PinIconHome.Wandered(tab));
        tab.Pinned = true;
        tab.PinHome = home;
        Assert.False(PinIconHome.Wandered(tab));
        tab.PinnedAsRow = true;
        Assert.True(PinIconHome.Wandered(tab));
        tab.Url = home + "/";
        Assert.False(PinIconHome.Wandered(tab));
        tab.PinHome = home + "/new";
        Assert.True(PinIconHome.Wandered(tab));
        tab.PinHome = tab.Url;
        Assert.False(PinIconHome.Wandered(tab));
    }
}
