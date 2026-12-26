using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HistoryPickTests
{
    [Fact]
    public void ShiftAndControlSelectRangesWhilePlainClicksAreReservedForOpening()
    {
        var pick = new HistoryPick();
        string[] order = ["a", "b", "c", "d", "e"];
        pick.Click(order, "b", false, false);
        Assert.False(pick.Picking);
        pick.Begin();
        pick.Click(order, "b", false, false);
        pick.Click(order, "d", false, true);
        Assert.True(pick.Picked.SetEquals(["b", "c", "d"]));
        pick.Click(order, "a", true, true);
        Assert.True(pick.Picked.SetEquals(["a", "b", "c", "d"]));
        pick.Click(order, "c", true, false);
        Assert.True(pick.Picked.SetEquals(["a", "b", "d"]));
        pick.Click(order, "c", true, false);
        Assert.True(pick.Picked.SetEquals(["a", "b", "c", "d"]));
        pick.Click(order, "missing", true, false);
        Assert.Equal("c", pick.Anchor);
        pick.Cancel();
        Assert.Null(pick.Anchor);
        Assert.False(pick.Picking);
        Assert.Empty(pick.Picked);
    }

    [Fact]
    public void SelectAllRespectsTheFilteredOrder()
    {
        var pick = new HistoryPick();
        pick.SelectAll(["d", "c", "b"]);
        Assert.True(pick.Picked.SetEquals(["b", "c", "d"]));
        Assert.Equal("d", pick.Anchor);
        pick.Click(["a", "b"], "b", false, true);
        Assert.True(pick.Picked.SetEquals(["b"]));
    }
}
