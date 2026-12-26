using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PlayerTests
{
    private readonly Preferences prefs = new();
    private readonly PlayerStack player = new();
    private readonly Tab first = new(), second = new(), third = new();

    [Fact]
    public void TheNewestOutOfSightLeadsAndEveryVisibleSplitPaneStaysOut()
    {
        var space = new Workspace { Tabs = [first, second, third], ActiveId = first.Id };
        IReadOnlyList<Tab> Rows() => player.Rows(prefs, [space], space, false);
        player.Heard(first.Id, true);
        Assert.Empty(Rows());
        space.ActiveId = second.Id;
        Assert.Equal([first], Rows());
        player.Heard(third.Id, true);
        Assert.Equal([third, first], Rows());
        space.ActiveId = third.Id;
        Assert.Equal([first], Rows());
        space.Splits.Add([third.Id, first.Id]);
        Assert.Empty(Rows());
        space.Splits.Clear();
        player.Heard(third.Id, false);
        space.ActiveId = second.Id;
        Assert.Equal([first], Rows());
        player.Heard(first.Id, false);
        Assert.Empty(Rows());
    }

    [Fact]
    public void PausedFromTheRowStaysUntilPlayedDismissedOrGone()
    {
        var space = new Workspace { Tabs = [first, second, third], ActiveId = first.Id };
        IReadOnlyList<Tab> Rows() => player.Rows(prefs, [space], space, false);
        player.Heard(second.Id, true);
        player.Pause(second.Id);
        player.Heard(second.Id, false);
        Assert.True(player.IsPaused(second.Id));
        Assert.Equal([second], Rows());
        player.PutAway(second.Id);
        Assert.Empty(Rows());
        player.Heard(second.Id, true);
        player.Heard(third.Id, true);
        player.Pause(second.Id);
        player.Heard(second.Id, true);
        Assert.False(player.IsPaused(second.Id));
        Assert.Equal([second, third], Rows());
        player.Forget(second.Id);
        space.Tabs.Remove(third);
        Assert.Empty(Rows());
    }

    [Fact]
    public void PendingFloatChecksHideOnlyTheirOwnTabUntilAllHaveAnswered()
    {
        var space = new Workspace { Tabs = [first, second, third], ActiveId = first.Id };
        IReadOnlyList<Tab> Rows() => player.Rows(prefs, [space], space, false);
        player.Heard(second.Id, true);
        player.Heard(third.Id, true);
        player.Holds.Begin(third.Id);
        player.Holds.Begin(third.Id);
        player.Holds.Begin(second.Id);
        player.Holds.End(third.Id);
        player.Holds.End(second.Id);
        Assert.Equal([second], Rows());
        player.Holds.End(third.Id);
        Assert.Equal([third, second], Rows());
        player.Picture(third.Id, true);
        Assert.True(player.IsPictured(third.Id));
        Assert.Equal([second], Rows());
        player.Picture(third.Id, false);
        Assert.Equal([third, second], Rows());
        player.Picture(third.Id, true);
        player.Forget(third.Id);
        Assert.False(player.IsPictured(third.Id));
    }

    [Fact]
    public void ThePlayerNeedsTitlesAndThePreference()
    {
        var space = new Workspace { Tabs = [first, second], ActiveId = first.Id };
        IReadOnlyList<Tab> Rows() => player.Rows(prefs, [space], space, false);
        player.Heard(second.Id, true);
        Assert.Equal([second], Rows());
        prefs.ShowsPlayer = false;
        Assert.Empty(Rows());
        prefs.ShowsPlayer = true;
        prefs.Layout = TabLayout.AcrossTop;
        Assert.Empty(Rows());
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Icons;
        Assert.Empty(Rows());
        prefs.Sidebar = SidebarState.Full;
        prefs.Narrowed = true;
        Assert.Empty(Rows());
    }

    [Fact]
    public void ParkedAndPinnedPlayersAreIncludedWithinTheCurrentPrivacyBoundary()
    {
        first.Pinned = true;
        var outside = new Tab();
        var hidden = new Tab { Private = true };
        var current = new Workspace { Tabs = [first, second, hidden], ActiveId = second.Id };
        var parked = new Workspace { Tabs = [third] };
        var work = new Workspace { Profile = "Work", Tabs = [outside] };
        Workspace[] spaces = [current, work, parked];
        foreach (var tab in new[] { first, second, third, outside, hidden }) player.Heard(tab.Id, true);
        Assert.Equal([third, first], player.Rows(prefs, spaces, current, false));
        Assert.Equal([hidden], player.Rows(prefs, spaces, current, true));
    }
}
