using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SplitLayoutTests
{
    private static Browser Open(int count, out Tab[] tabs, Preferences? prefs = null)
    {
        tabs = Enumerable.Range(0, count).Select(i => new Tab { Url = $"https://example.test/{i}" }).ToArray();
        var space = new Workspace { Tabs = tabs.ToList(), ActiveId = tabs[0].Id };
        var browser = new Browser(new WindowSession { SpaceId = space.Id, Spaces = [space] }, prefs ?? new Preferences());
        browser.Restore();
        return browser;
    }

    [Fact]
    public void TheColumnTakesDropsByDefaultButAllOtherOptionsAreOptIn()
    {
        var prefs = new Preferences();
        Assert.True(prefs.SplitsOnDrop);
        Assert.False(prefs.SplitsSideBySide);
        Assert.False(prefs.SplitControls);
        Assert.False(prefs.PaneToolbars);
        prefs.SplitsSideBySide = prefs.SplitControls = prefs.PaneToolbars = true;
        Assert.True(prefs.SplitsInOneLine);
        Assert.False(prefs.PaneToolbarsFor(2));
        prefs.AlwaysShowAddress = prefs.AddressAbovePage = true;
        Assert.False(prefs.PaneToolbarsFor(1));
        Assert.True(prefs.PaneToolbarsFor(2));
        prefs.SplitsOnDrop = false;
        Assert.False(prefs.SplitsInOneLine);
        var saved = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.True(saved.SplitsSideBySide && saved.SplitControls && saved.PaneToolbarsFor(3));
        saved.SplitsOnDrop = true;
        saved.Layout = TabLayout.AcrossTop;
        Assert.False(saved.SplitsInOneLine);
        Assert.False(saved.PaneToolbarsFor(2));
    }

    [Fact]
    public void ChangingPlacesKeepsTheWidthsAndMovesOnlyTheNeighbours()
    {
        var browser = Open(4, out var tabs);
        var a = tabs[0]; var b = tabs[1]; var c = tabs[2];
        Assert.True(browser.Split(a, b));
        Assert.True(browser.Space.SetSplitWidths(browser.Space.Panes, [300, 700]));
        Assert.True(browser.MoveInSplit(a, 1));
        Assert.Equal([b.Id, a.Id], browser.Space.Panes);
        Assert.Equal(.7, browser.Space.PaneShare(b.Id), 6);
        Assert.Equal(.3, browser.Space.PaneShare(a.Id), 6);
        Assert.Equal([b, a, c, tabs[3]], browser.Space.Tabs);
        Assert.False(browser.MoveInSplit(b, -1));
        Assert.False(browser.MoveInSplit(a, 0));
        Assert.Equal(b, browser.Active);
        Assert.True(browser.MoveInSplit(a, -1));
        Assert.True(browser.Split(b, c));
        Assert.True(browser.MoveInSplit(a, 1));
        Assert.Equal([b.Id, a.Id, c.Id], browser.Space.Panes);
        Assert.Equal(1d / 3, browser.Space.PaneShare(b.Id), 6);
        Assert.False(browser.MoveInSplit(c, 1));
        Assert.True(browser.SwapSplit(c));
        Assert.Equal([c.Id, a.Id, b.Id], browser.Space.Panes);
        Assert.Equal([c, a, b, tabs[3]], browser.Space.Tabs);
    }

    [Fact]
    public void TakingOneOutKeepsTheOtherPagesAndClosingOnePreservesThePair()
    {
        var browser = Open(4, out var t);
        foreach (var tab in t.Skip(1)) Assert.True(browser.Split(t[0], tab));
        Assert.True(browser.LeaveSplit(t[1]));
        Assert.Equal([t[0].Id, t[2].Id, t[3].Id], browser.Space.Panes);
        Assert.Contains(t[1], browser.Space.Tabs);
        browser.CloseOne(t[3]);
        Assert.Equal([t[0].Id, t[2].Id], browser.Space.Panes);
        Assert.True(browser.LeaveSplit(t[0]));
        Assert.Empty(browser.Space.Splits);
        Assert.False(browser.LeaveSplit(t[0]));
        Assert.Equal(3, browser.Space.Tabs.Count);
    }

    [Fact]
    public void DividerSharesSurviveAWindowSnapshotAndOmitPrivatePages()
    {
        var browser = Open(4, out var t);
        t[2].Private = t[3].Private = true;
        Assert.True(browser.Split(t[0], t[1]));
        Assert.True(browser.Space.SetSplitWidths(browser.Space.Panes, [7, 3]));
        Assert.True(browser.Split(t[2], t[3]));
        Assert.True(browser.Space.SetSplitWidths(browser.Space.Panes, [8, 2]));
        var saved = JsonSerializer.Deserialize<Workspace>(JsonSerializer.Serialize(browser.Space.Snapshot()))!;
        saved.Validate();
        Assert.Single(saved.Splits);
        Assert.Equal(.7, saved.PaneShare(t[0].Id), 6);
        Assert.Equal(.3, saved.PaneShare(t[1].Id), 6);
        Assert.Equal(2, saved.SplitWidths.Count);
        Assert.DoesNotContain(t[2].Id, saved.SplitWidths.Keys);
    }

    [Fact]
    public void OlderSessionsAndInvalidDividerSizesAreSafe()
    {
        var browser = Open(3, out var t);
        var space = browser.Space;
        space.Splits.Add([t[0].Id, t[1].Id]);
        Assert.Equal(.5, space.PaneShare(t[0].Id));
        Assert.False(space.SetSplitWidths(space.Panes, [0, 0]));
        Assert.False(space.SetSplitWidths(space.Panes, [double.NaN, 1]));
        Assert.False(space.SetSplitWidths(space.Panes, [2, 1, 3]));
        Assert.True(space.SetSplitWidths(space.Panes, [1, 99]));
        Assert.Equal(.2, space.PaneShare(t[0].Id), 6);
        Assert.Equal(.8, space.PaneShare(t[1].Id), 6);
        var shares = SplitLayout.Clamp([.01, .01, .28, .70]);
        Assert.Equal(.1, shares[0]);
        Assert.Equal(.1, shares[1]);
        Assert.True(shares[2] > .1 && shares[2] < .28);
        Assert.Equal(1, shares.Sum(), 7);
    }

    [Theory]
    [InlineData(0, 10, SplitSide.Left)]
    [InlineData(99, 30, SplitSide.Left)]
    [InlineData(100, 19, SplitSide.Right)]
    [InlineData(199, 26, SplitSide.Right)]
    [InlineData(200, 19, null)]
    [InlineData(50, 9.99, null)]
    [InlineData(50, 30.01, null)]
    public void OnlyTheMiddleHalfOfTheRowCanMakeASplit(double x, double y, SplitSide? expected) =>
        Assert.Equal(expected, SplitLayout.DropSide(x, y, 200, 40));

    [Fact]
    public void ACarriedTabJoinsBesideTheTargetLeavingItsOldSplitIntact()
    {
        var browser = Open(6, out var t);
        Assert.True(browser.Split(t[0], t[1]));
        Assert.True(browser.Split(t[0], t[2]));
        Assert.True(browser.DropOnTab(t[0], t[4], SplitSide.Left));
        Assert.Equal([t[0].Id, t[4].Id], browser.Space.Panes);
        Assert.Contains(browser.Space.Splits, group => group.SequenceEqual([t[1].Id, t[2].Id]));
        Assert.Equal(t[0], browser.Active);
        Assert.True(browser.DropOnTab(t[5], t[0], SplitSide.Right));
        Assert.Equal([t[0].Id, t[5].Id, t[4].Id], browser.Space.Panes);
        Assert.False(browser.DropOnTab(t[0], t[4], SplitSide.Left));
        Assert.True(browser.DropOnTab(t[3], t[4], SplitSide.Right));
        Assert.False(browser.DropOnTab(t[1], t[3], SplitSide.Right));
        Assert.Equal(2, browser.Space.Splits.Count);
    }

    [Fact]
    public void PrivatePinnedForeignAndDisabledDropsAreRejected()
    {
        var prefs = new Preferences();
        var browser = Open(3, out var t, prefs);
        t[1].Private = true;
        Assert.False(browser.DropOnTab(t[1], t[0], SplitSide.Left));
        t[1].Private = false;
        t[1].Pinned = true;
        Assert.False(browser.DropOnTab(t[1], t[0], SplitSide.Left));
        Assert.False(browser.DropOnTab(t[0], t[1], SplitSide.Left));
        Assert.False(browser.DropOnTab(t[0], new Tab(), SplitSide.Left));
        prefs.SplitsOnDrop = false;
        Assert.False(browser.DropOnTab(t[2], t[0], SplitSide.Right));
        Assert.Empty(browser.Space.Splits);
        Assert.True(browser.Split(t[2], t[0]));
    }
}
