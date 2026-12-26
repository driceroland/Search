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

    [Fact]
    public void WholeEdgeDropKeepsTheOldRowAsOneResizedLane()
    {
        var browser = Open(4, out var t);
        Assert.True(browser.PairTabs(t[0], t[1]));
        Assert.True(browser.ResizeSplit([.65, .35]));
        Assert.True(browser.DropOnPane(t[2], t[1], SplitEdge.Bottom, whole: true));

        var shape = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal(SplitAxis.Vertical, shape.Axis);
        Assert.Equal([2, 1], shape.Lanes);
        Assert.Equal([t[0].Id, t[1].Id, t[2].Id], shape.Tabs);
        Assert.Equal([.65, .35, 1], shape.Across);
        Assert.Null(browser.PreviewPaneDrop(t[3], t[2], SplitEdge.Right, whole: true));
        Assert.False(shape.Fits(506, 800));
        Assert.False(shape.Fits(1200, 326));
        Assert.True(shape.Fits(507, 327));

        var geometry = shape.Geometry(1007, 607);
        Assert.Equal(new SplitFrame(0, 0, 650, 300), geometry.Pages[0]);
        Assert.Equal(new SplitFrame(657, 0, 350, 300), geometry.Pages[1]);
        Assert.Equal(new SplitFrame(0, 307, 1007, 300), geometry.Pages[2]);
        Assert.Collection(geometry.Seams,
            seam => Assert.Equal(new SplitSeam(0, 0, true, new(650, 0, 7, 300)), seam),
            seam => Assert.Equal(new SplitSeam(null, 0, false, new(0, 300, 1007, 7)), seam));

        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.True(browser.Space.ShapeFor(browser.Space.Panes).IsRow);
        Assert.Equal(.65, browser.Space.PaneShare(t[0].Id), 8);
    }

    [Fact]
    public void CarryingTwoStackedGroupsMakesAFourPaneGridAndUndoRestoresBothGroups()
    {
        var browser = Open(5, out var t);
        var destination = new TabGroup();
        var original = new TabGroup();
        browser.Space.Groups.AddRange([destination, original]);
        t[0].GroupId = t[1].GroupId = destination.Id;
        t[2].GroupId = t[3].GroupId = original.Id;
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.True(browser.ResizeSplit([.6, .4]));
        Assert.True(browser.DropOnPane(t[3], t[2], SplitEdge.Bottom));
        Assert.True(browser.ResizeSplit([.35, .65]));
        Assert.True(browser.DropOnPane(t[3], t[0], SplitEdge.Right, carrySplit: true));

        var shape = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal(SplitAxis.Horizontal, shape.Axis);
        Assert.Equal([2, 2], shape.Lanes);
        Assert.Equal([.6, .4, .35, .65], shape.Across);
        Assert.Equal(t.Take(4).Select(tab => tab.Id), shape.Tabs);
        Assert.All(t.Take(4), tab => Assert.Equal(destination.Id, tab.GroupId));
        Assert.Same(t[3], browser.Active);
        Assert.False(browser.CanAddSplitPane(t[3]));
        Assert.False(browser.DropOnPane(t[4], t[3], SplitEdge.Right, whole: true));

        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(2, browser.Space.Splits.Count);
        Assert.Contains(original, browser.Space.Groups);
        Assert.Equal(original.Id, t[2].GroupId);
        Assert.Equal(.6, browser.Space.ShapeFor(browser.Space.Splits[0]).Along[0], 8);
        Assert.Equal(.35, browser.Space.ShapeFor(browser.Space.Splits[1]).Along[0], 8);

        Assert.True(browser.DropOnPane(t[3], t[0], SplitEdge.Right, carrySplit: true));
        Assert.True(browser.DropOnPane(t[0], t[2], SplitEdge.Bottom));
        Assert.Equal(4, browser.Space.Panes.Count);
        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(shape.Tabs, browser.Space.Panes);

        Assert.True(browser.LeaveSplit(t[0]));
        Assert.Equal([1, 2], browser.Space.ShapeFor(browser.Space.Panes).Lanes);
        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(shape.Across, browser.Space.ShapeFor(browser.Space.Panes).Across);
    }

    [Fact]
    public void EachDividerResizesItsOwnAxisAndTheShapeSurvivesAWorkspaceSnapshot()
    {
        var browser = Open(4, out var t);
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.True(browser.DropOnPane(t[2], t[0], SplitEdge.Right, whole: true));
        Assert.True(browser.DropOnPane(t[3], t[2], SplitEdge.Bottom));
        var shape = browser.Space.ShapeFor(browser.Space.Panes);
        var geometry = shape.Geometry(1007, 707);
        var leftSeam = Assert.Single(geometry.Seams, seam => seam.Lane == 0);
        Assert.False(leftSeam.Upright);
        Assert.True(browser.ResizeSplit(shape.Resize(leftSeam, [400, 300])));
        var resized = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal(shape.Along, resized.Along);
        Assert.Equal(shape.Across[2..], resized.Across[2..]);
        Assert.True(browser.UndoSplitSize());
        Assert.Equal(shape.Across, browser.Space.ShapeFor(browser.Space.Panes).Across);

        Assert.True(browser.ResizeSplit(shape.Resize(leftSeam, [400, 300])));
        var clone = JsonSerializer.Deserialize<Workspace>(JsonSerializer.Serialize(browser.Space.Snapshot()))!;
        clone.Validate();
        Assert.Equal(resized.Tabs, clone.Panes);
        Assert.Equal(resized.Geometry(1007, 707).Pages, clone.ShapeFor(clone.Panes).Geometry(1007, 707).Pages);

        browser.Select(t[3]);
        browser.CloseOne(t[3], remember: false);
        Assert.Same(t[2], browser.Active);
        Assert.Equal([2, 1], browser.Space.ShapeFor(browser.Space.Panes).Lanes);
        Assert.True(browser.LeaveSplit(t[2]));
        var vertical = browser.Space.ShapeFor(browser.Space.Splits.Single());
        Assert.Equal(SplitAxis.Vertical, vertical.Axis);
        Assert.Equal(4d / 7, vertical.Along[0], 8);
    }

    [Fact]
    public void PeeksAndLinksCanJoinTheOriginatingLaneEvenWhenAnotherPaneHasFocus()
    {
        var browser = Open(5, out var t);
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.Same(t[1], browser.Active);
        Assert.True(browser.PairTabs(t[0], t[2], beside: true));
        Assert.Equal([t[0].Id, t[2].Id, t[1].Id], browser.Space.Panes);
        Assert.Equal([2, 1], browser.Space.ShapeFor(browser.Space.Panes).Lanes);
        Assert.Same(t[2], browser.Active);
        Assert.True(browser.PairTabs(t[1], t[3], beside: true));
        Assert.Equal([2, 2], browser.Space.ShapeFor(browser.Space.Panes).Lanes);
        Assert.False(browser.PairTabs(t[0], t[4], beside: true));
        Assert.Contains(t[4], browser.Space.Tabs);
    }

    [Fact]
    public void AnOpenTabFillsABlankPaneWithoutChangingItsGeometry()
    {
        var browser = Open(5, out var t);
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.True(browser.ResizeSplit([.6, .4]));
        Assert.True(browser.DropOnPane(t[2], t[0], SplitEdge.Right, whole: true));
        Assert.True(browser.SplitWithNewTab(t[2]));
        var blank = browser.Active!;
        var before = browser.Space.ShapeFor(browser.Space.Panes);
        t[3].Private = true;
        Assert.False(browser.FillSplitPane(blank, t[3]));
        Assert.False(browser.FillSplitPane(blank, t[0]));
        Assert.True(browser.FillSplitPane(blank, t[4]));
        var after = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal(before.Tabs.Select(id => id == blank.Id ? t[4].Id : id), after.Tabs);
        Assert.Equal(before.Geometry(1007, 907).Pages, after.Geometry(1007, 907).Pages);
        Assert.DoesNotContain(blank, browser.Space.Tabs);
        Assert.Same(t[4], browser.Active);
    }

    [Fact]
    public void ReopeningARemovedPaneRestoresTheMixedSplitAndItsDividerShares()
    {
        var browser = Open(4, out var t);
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.True(browser.ResizeSplit([.4, .6]));
        Assert.True(browser.DropOnPane(t[2], t[0], SplitEdge.Right, whole: true));
        var shape = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal([2, 1], shape.Lanes);

        browser.CloseOne(t[0]);
        Assert.True(browser.Space.ShapeFor(browser.Space.Panes).IsRow);
        Assert.Same(t[0], browser.Reopen());
        var reopened = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal(shape.Tabs, reopened.Tabs);
        Assert.Equal(shape.Geometry(1200, 900).Pages, reopened.Geometry(1200, 900).Pages);
    }

    [Fact]
    public void ReorderingASplitRowMovesEveryPageAndKeepsItsShape()
    {
        var browser = Open(4, out var t);
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        t[3].GroupId = group.Id;
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.True(browser.ResizeSplit([.4, .6]));
        var initial = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.True(browser.MoveSplitRow(t[1], t[3], after: true));
        Assert.Equal([t[2], t[3], t[0], t[1]], browser.Space.Tabs);
        Assert.Equal(group.Id, t[0].GroupId);
        Assert.Equal(group.Id, t[1].GroupId);
        Assert.Same(initial, browser.Space.ShapeFor(browser.Space.Panes));
        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(t, browser.Space.Tabs);
        Assert.Null(t[0].GroupId);
        Assert.Null(t[1].GroupId);
    }

    [Fact]
    public void InactiveSplitsRestoreTheirFocusedPaneAndForgetRemovedPrivatePanes()
    {
        var browser = Open(6, out var t);
        Assert.True(browser.PairTabs(t[0], t[1]));
        Assert.True(browser.PairTabs(t[2], t[3]));
        Assert.True(browser.DropOnPane(t[4], t[2], SplitEdge.Bottom));
        browser.Select(t[3]);
        browser.Select(t[5]);
        t[0].LastUsed = t[2].LastUsed = DateTimeOffset.UtcNow.AddDays(1);
        t[3].Private = true;

        var json = JsonSerializer.Serialize(browser.Session.Snapshot());
        var restored = new Browser(JsonSerializer.Deserialize<WindowSession>(json)!, new Preferences());
        restored.Restore();
        Tab Page(int index) => restored.Space.Tabs.Single(tab => tab.Id == t[index].Id);
        Assert.Same(Page(5), restored.Active);
        Assert.Same(Page(1), restored.SplitEntry(Page(0)));
        Assert.Same(Page(2), restored.SplitEntry(Page(2)));
        Assert.DoesNotContain(t[3].Id, restored.Space.SplitFocus);
    }

    [Fact]
    public void MovingASettledPanePartsOnlyThatPaneAndUndoRestoresTheInactiveSplit()
    {
        var browser = Open(5, out var t);
        Assert.True(browser.DropOnPane(t[1], t[0], SplitEdge.Bottom));
        Assert.True(browser.DropOnPane(t[2], t[0], SplitEdge.Right, whole: true));
        var shape = browser.Space.ShapeFor(browser.Space.Panes);
        browser.Select(t[1]);
        browser.Select(t[4]);
        var group = new TabGroup();
        browser.Space.Groups.Add(group);
        t[3].GroupId = group.Id;

        Assert.False(browser.MoveSplitRow(t[1], t[0], after: false, separate: true));
        Assert.True(browser.MoveSplitRow(t[1], t[3], after: true, separate: true));
        var remaining = browser.Space.Splits.Single();
        Assert.Equal([t[0].Id, t[2].Id], remaining);
        Assert.Equal([t[0], t[2], t[3], t[1], t[4]], browser.Space.Tabs);
        Assert.Equal(group.Id, t[1].GroupId);
        Assert.Same(t[4], browser.Active);

        Assert.Empty(browser.UndoSplitEdit()!);
        Assert.Equal(t, browser.Space.Tabs);
        Assert.Null(t[1].GroupId);
        Assert.Same(shape, browser.Space.ShapeFor(browser.Space.Splits.Single()));
        Assert.Same(t[1], browser.SplitEntry(t[0]));
    }

    [Theory]
    [InlineData(20, 300, SplitEdge.Left)]
    [InlineData(990, 300, SplitEdge.Right)]
    [InlineData(500, 35, SplitEdge.Top)]
    [InlineData(500, 585, SplitEdge.Bottom)]
    [InlineData(500, 300, null)]
    public void TheStageChoosesTheNearestAllowedEdgeAndLeavesItsCenterFree(double x, double y, SplitEdge? edge) =>
        Assert.Equal(edge, SplitLayout.DropEdge(new(0, 0, 1000, 600), x, y));

    [Fact]
    public void AShownEdgeHasSlackAndForbiddenEdgesStayOutOfTheDropZone()
    {
        var frame = new SplitFrame(0, 0, 1000, 600);
        Assert.Null(SplitLayout.DropEdge(frame, 410, 300));
        Assert.Equal(SplitEdge.Left, SplitLayout.DropEdge(frame, 410, 300, SplitEdge.Left));
        Assert.Null(SplitLayout.DropEdge(frame, 500, 4, allowed: SplitShape.IsAcross));
    }
}
