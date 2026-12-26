using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TabJumpsTests
{
    private readonly Guid a = Guid.NewGuid(), b = Guid.NewGuid(), c = Guid.NewGuid(), d = Guid.NewGuid();

    private static TabJumps Trail(params Guid[] ids)
    {
        var trail = new TabJumps();
        foreach (var id in ids) trail.Visit(id);
        return trail;
    }

    [Fact]
    public void BackAndForwardWalkAcrossTheEntireTrail()
    {
        var trail = Trail(a, b, c, d);
        foreach (var row in new[] { c, b, a }) Assert.Equal(row, trail.Step(true, _ => true));
        Assert.Null(trail.Step(true, _ => true));
        foreach (var row in new[] { b, c, d }) Assert.Equal(row, trail.Step(false, _ => true));
        Assert.Null(trail.Step(false, _ => true));
    }

    [Fact]
    public void EachTabCountsOnceAtItsLatestPosition()
    {
        var trail = Trail(a, b, a, b);
        Assert.Equal(new[] { a, b }, trail.Trail);
        Assert.Equal(a, trail.Step(true, _ => true));
        Assert.Null(trail.Step(true, _ => true));
    }

    [Fact]
    public void VisitingTheCurrentTabKeepsForwardHistoryAndBranchingDropsIt()
    {
        var trail = Trail(a, b, c);
        trail.Step(true, _ => true);
        trail.Visit(b);
        Assert.Equal(c, trail.Step(false, _ => true));
        trail.Step(true, _ => true);
        trail.Step(true, _ => true);
        trail.Visit(d);
        Assert.Equal(new[] { a, d }, trail.Trail);
        Assert.Null(trail.Step(false, _ => true));
        Assert.Equal(a, trail.Step(true, _ => true));
    }

    [Fact]
    public void InaccessibleTabsRemainForLater()
    {
        var trail = Trail(a, b, c, d);
        Assert.Null(trail.Step(true, _ => false));
        Assert.Equal(3, trail.Index);
        Assert.Equal(a, trail.Step(true, id => id == a));
        Assert.Equal(c, trail.Step(false, id => id != b));
    }

    [Fact]
    public void KeepsTheMostRecentHundred()
    {
        var ids = Enumerable.Range(0, TabJumps.Limit + 20).Select(_ => Guid.NewGuid()).ToArray();
        var trail = Trail(ids);
        Assert.Equal(ids.Skip(20), trail.Trail);
        Assert.Equal(TabJumps.Limit - 1, trail.Index);
    }

    [Fact]
    public void BrowserSkipsClosedRowsAndTreatsASplitAsOneVisit()
    {
        var tabs = Enumerable.Range(1, 4).Select(n => new Tab { Url = "https://example.test/" + n }).ToList();
        var space = new Workspace { Tabs = tabs.ToList(), ActiveId = tabs[0].Id };
        var browser = new Browser(new WindowSession { SpaceId = space.Id, Spaces = [space] }, new());
        browser.Restore();
        foreach (var index in new[] { 0, 2, 1, 3 }) browser.Select(tabs[index]);
        void Jump(bool back, int index)
        {
            var target = browser.VisitedTab(back);
            Assert.Same(tabs[index], target);
            browser.Select(target!);
        }
        Jump(true, 1);
        Jump(true, 2);
        Jump(false, 1);
        browser.CloseOne(tabs[2]);
        Jump(true, 0);
        space.Splits.Add([tabs[0].Id, tabs[1].Id]);
        browser.Select(tabs[1]);
        browser.Select(tabs[3]);
        Jump(true, 1);
        Jump(false, 3);
    }
}
