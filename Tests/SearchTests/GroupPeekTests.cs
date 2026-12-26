using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class GroupPeekTests
{
    [Theory]
    [InlineData(TabLayout.AcrossTop, false)]
    [InlineData(TabLayout.Sidebar, false)]
    [InlineData(TabLayout.Sidebar, true)]
    public void OnlyOwnPagesInCollapsedGroupsAppear(TabLayout layout, bool pinned)
    {
        var prefs = new Preferences { Layout = layout, ListPins = true, NewTabPosition = NewTabPlacement.End };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var group = new TabGroup { PinFolder = pinned, Collapsed = true };
        var nested = new TabGroup { PinFolder = pinned, ParentId = group.Id };
        browser.Space.Groups.AddRange([group, nested]);
        var tabs = Enumerable.Range(1, 6).Select(i => browser.Open($"https://example.org/{i}", select: false)).ToArray();
        foreach (var member in tabs) member.SetPin(pinned, pinned, group.Id);
        tabs[5].GroupId = nested.Id;
        var instant = DateTimeOffset.UnixEpoch;
        foreach (var i in new[] { 0, 2, 4 })
        {
            tabs[i].Looked = true;
            tabs[i].LastUsed = i == 2 ? instant.AddMinutes(1) : instant;
        }
        Assert.False(prefs.PinFolderPeek);
        Assert.Empty(browser.FolderPages(group.Id));
        prefs.PinFolderPeek = true;
        Assert.Empty(browser.FolderPages(Guid.NewGuid()));
        group.Collapsed = false;
        Assert.Empty(browser.FolderPages(group.Id));
        group.Collapsed = true;
        Assert.Equal([tabs[2], tabs[0], tabs[4], tabs[1], tabs[3]], browser.FolderPages(group.Id));
        browser.Select(tabs[3], keepFolded: true);
        Assert.Same(tabs[3], browser.Active);
        Assert.True(group.Collapsed);
        Assert.Same(tabs[3], browser.FolderPages(group.Id)[0]);
        browser.Space.Groups.Remove(group);
        Assert.Empty(browser.FolderPages(group.Id));
    }
}
