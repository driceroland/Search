using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinFoldersTests
{
    private static Browser Example()
    {
        var browser = new Browser(new WindowSession(), new() { ListPins = true, PinFolderKeepsOpen = true });
        browser.Restore();
        return browser;
    }

    private static Tab Pin(Browser browser, TabGroup? group, string path)
    {
        var tab = browser.Open("https://example.org/" + path, select: false);
        tab.SetPin(true, true, group?.Id);
        return tab;
    }

    [Fact]
    public void DeepestFirstKeepsFiveLevelsAndDuplicatesKeepTheFirstFolder()
    {
        var space = new Workspace();
        var chain = Enumerable.Range(0, 40).Select(i => new TabGroup { PinFolder = true, Name = i.ToString() }).ToArray();
        for (var i = 1; i < chain.Length; i++) chain[i].ParentId = chain[i - 1].Id;
        space.Groups.AddRange(chain.Reverse());
        space.Groups.Add(new() { Id = chain[1].Id, Name = "Duplicate" });
        PinTree.Normalize(space);
        Assert.Equal(40, space.Groups.Count);
        Assert.Same(chain[1], space.Groups.Single(group => group.Id == chain[1].Id));
        Assert.All(chain.Skip(4), item => Assert.Equal(chain[3].Id, item.ParentId));
        Assert.Equal(5, PinTree.Depth(space, chain[^1].Id));
        Assert.False(PinTree.CanMake(space, chain[^1].Id));
        Assert.True(PinTree.CanMake(space, chain[3].Id));
    }

    [Fact]
    public void MissingParentsSelfReferencesAndLoopsCannotHidePins()
    {
        var space = new Workspace();
        var groups = Enumerable.Range(0, 6).Select(_ => new TabGroup { PinFolder = true }).ToArray();
        space.Groups.AddRange(groups);
        groups[0].ParentId = groups[1].Id;
        groups[1].ParentId = groups[2].Id;
        groups[2].ParentId = groups[1].Id;
        groups[3].ParentId = groups[3].Id;
        groups[4].ParentId = Guid.NewGuid();
        var pin = new Tab { Pinned = true, PinnedAsRow = true, GroupId = Guid.NewGuid() };
        space.Tabs.Add(pin);
        PinTree.Normalize(space);
        Assert.Null(groups[1].ParentId);
        Assert.Null(groups[3].ParentId);
        Assert.Null(groups[4].ParentId);
        Assert.Null(pin.GroupId);
        Assert.Equal(2, PinTree.Depth(space, groups[0].Id));
        Assert.Same(pin, Assert.Single(PinTree.Ordered(space, space.Tabs)));
    }

    [Fact]
    public void ChildrenPrecedeDirectPinsThenLooseRowsRegardlessOfFolding()
    {
        var browser = Example();
        var loose = browser.Active!;
        var outer = browser.NewPinFolder("Outer")!;
        var inner = browser.NewPinFolder("Inner", outer.Id)!;
        var top = Pin(browser, null, "outside");
        var direct = Pin(browser, outer, "one");
        var child = Pin(browser, inner, "two");
        outer.Collapsed = true;
        Assert.Equal([child, direct, top, loose], browser.TabKeyOrder());
        Assert.True(browser.ShowInFoldedFolder(direct, outer, _ => true));
        Assert.False(browser.ShowInFoldedFolder(child, outer, _ => true));
        Assert.False(browser.ShowInFoldedFolder(direct, outer, _ => false));
        browser.Select(child, keepFolded: true);
        Assert.True(browser.ShowInFoldedFolder(child, outer, _ => false));
        Assert.False(browser.ShowInFoldedFolder(top, outer, _ => true));
        PinTree.Remove(browser.Space, outer);
        Assert.Null(inner.ParentId);
        Assert.Null(direct.GroupId);
        Assert.Equal(inner.Id, child.GroupId);
        Assert.True(child.Pinned);
    }

    [Fact]
    public void FoldersMoveBetweenSiblingsWithoutCyclesOrExcessDepth()
    {
        var browser = Example();
        var a = browser.NewPinFolder("A")!;
        var b = browser.NewPinFolder("B", a.Id)!;
        var c = browser.NewPinFolder("C", b.Id)!;
        var d = browser.NewPinFolder("D")!;
        var e = browser.NewPinFolder("E", d.Id)!;
        var f = browser.NewPinFolder("F", e.Id)!;
        Assert.False(PinTree.Move(browser.Space, a.Id, c.Id));
        Assert.False(PinTree.Move(browser.Space, a.Id, f.Id));
        Assert.True(PinTree.Move(browser.Space, a.Id, e.Id));
        Assert.Equal(5, PinTree.Depth(browser.Space, c.Id));
        Assert.Null(browser.NewPinFolder("Too deep", c.Id));
        Assert.True(PinTree.Move(browser.Space, a.Id, null, d.Id));
        Assert.Equal([a, d], browser.Space.Groups.Where(group => group.ParentId == null));
    }

    [Fact]
    public void MovingAFolderPreservesItsContentsAndSelectionAndStaysInsideTheProfile()
    {
        var browser = Example();
        var source = browser.Space;
        var parent = browser.NewPinFolder("Parent")!;
        var folder = browser.NewPinFolder("Moved", parent.Id)!;
        var nested = browser.NewPinFolder("Nested", folder.Id)!;
        var page = Pin(browser, nested, "kept");
        browser.Select(page);
        folder.Collapsed = true;
        var other = new Workspace { Profile = "Other" };
        var target = new Workspace();
        browser.Session.Spaces.AddRange([other, target]);
        Assert.False(browser.MovePinFolder(folder, other));
        Assert.True(browser.MovePinFolder(folder, target));
        Assert.Same(parent, Assert.Single(source.Groups));
        Assert.Equal([folder, nested], target.Groups);
        Assert.True(folder.Collapsed);
        Assert.Null(folder.ParentId);
        Assert.Same(page, Assert.Single(target.Tabs));
        Assert.NotSame(page, browser.Active);
        Assert.NotNull(browser.Active);
        Assert.False(browser.MovePinFolder(folder, target));
    }
}
