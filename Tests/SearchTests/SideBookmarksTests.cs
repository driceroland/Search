using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SideBookmarksTests
{
    [Fact]
    public void LayoutPreferencesSurviveRelaunchAndMovingTabsToTheTop()
    {
        var prefs = new Preferences();
        Assert.False(prefs.BookmarksInSidebar);
        Assert.False(prefs.SideBookmarks);
        prefs.BookmarksInSidebar = true;
        Assert.False(prefs.SideBookmarks);
        prefs.ShowBookmarksBar = true;
        Assert.True(prefs.SideBookmarks);
        Assert.False(prefs.BookmarksBarForTab(false, false));
        var json = System.Text.Json.JsonSerializer.Serialize(prefs);
        var stored = System.Text.Json.JsonSerializer.Deserialize<Preferences>(json)!;
        Assert.True(stored.SideBookmarks);
        stored.Layout = TabLayout.AcrossTop;
        Assert.False(stored.SideBookmarks);
        Assert.True(stored.BookmarksBarForTab(false, false));
        stored.Layout = TabLayout.Sidebar;
        Assert.True(stored.SideBookmarks);
        stored.BookmarksInSidebar = false;
        Assert.True(stored.ShowBookmarksBar);
    }

    [Fact]
    public void FoldersOpenInlineIndependentlyAndRetainTheInnerChoice()
    {
        var library = new Library();
        library.AddBookmarkFolder("Work");
        library.AddBookmarkFolder("Inner", "Work");
        Assert.True(library.ToggleBookmarkFolder("Work / Inner"));
        Assert.True(library.ToggleBookmarkFolder("Work"));
        var loaded = System.Text.Json.JsonSerializer.Deserialize<Library>(System.Text.Json.JsonSerializer.Serialize(library))!;
        Assert.Contains("Work", loaded.ExpandedBookmarkFolders);
        Assert.False(loaded.ToggleBookmarkFolder("Work"));
        Assert.Contains("Work / Inner", loaded.ExpandedBookmarkFolders);
        Assert.True(loaded.RemoveBookmarkFolder("Work"));
        Assert.Empty(loaded.ExpandedBookmarkFolders);
    }
}
