using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarkAllTabsTests
{
    [Fact]
    public void SavesAnOrderedSnapshotInTheChosenFolderWithDuplicatesAndWithoutPrivatePages()
    {
        const string one = "https://example.com/one", two = "https://example.com/two";
        var first = new Tab { Url = one, Title = "First" };
        var work = new Library();
        var personal = new Library();
        work.AddBookmarkFolder("Reading");
        var existing = work.AddBookmark("Already bookmarked", one);
        var pages = Library.BookmarkableTabs([
            first, new() { Url = two, Title = "Second" }, new() { Url = one, Title = "First again" },
            new() { Url = Address.Settings }, new(), new() { Url = "https://secret.example/", Private = true }
        ]);
        Assert.Equal(3, pages.Count);
        Assert.Same(existing, Assert.Single(work.Bookmarks));
        first.Url = two;
        first.Title = "Changed";
        Assert.Equal(3, work.BookmarkAllTabs(pages, "Window Tabs", "Reading"));
        var folder = Assert.Single(work.BookmarkTree()[0].Children);
        Assert.Equal("Reading / Window Tabs", folder.Path);
        Assert.Equal(["First", "Second", "First again"], folder.Children.Select(n => n.Label));
        Assert.Equal([one, two, one], folder.Children.Select(n => n.Site!.Url));
        Assert.Same(existing, work.Bookmarks[^1]);
        Assert.Empty(personal.BookmarkTree());
        var other = new Library();
        Assert.Equal(4, other.MergeBookmarksHtml(work.ExportBookmarks()));
        Assert.Equal(0, other.MergeBookmarksHtml(work.ExportBookmarks()));
        Assert.Equal(work.Bookmarks, other.Bookmarks);
    }

    [Fact]
    public void NoValidPagesAndCancelledDialogsDoNotCreateFolders()
    {
        var books = new Library();
        var empty = Library.BookmarkableTabs([new(), new() { Url = Address.Downloads },
            new() { Url = "javascript:void(0)" }, new() { Url = "https://private.example/", Private = true }]);
        Assert.Empty(empty);
        Assert.Equal(0, books.BookmarkAllTabs(empty, "Empty"));
        var pages = Library.BookmarkableTabs([new() { Url = "https://example.com/", Title = "Home" }]);
        Assert.Single(pages);
        Assert.Empty(books.BookmarkTree());
        Assert.Equal(0, books.BookmarkAllTabs(pages, "No parent", "Removed"));
        Assert.Equal(0, books.BookmarkAllTabs(pages, " \n"));
        Assert.Empty(books.BookmarkTree());
    }

    [Fact]
    public void EditingOneOfTwoIdenticalRowsLeavesTheOtherUntouched()
    {
        var library = new Library();
        var tab = new Tab { Title = "Same", Url = "https://same.example/" };
        var pages = Library.BookmarkableTabs([tab, tab]);
        Assert.Equal(2, library.BookmarkAllTabs(pages, "Window"));
        var first = library.Bookmarks[0];
        var second = library.Bookmarks[1];
        Assert.Equal(first, second);
        Assert.True(library.EditBookmark(second, "Only the second", second.Url, "Window"));
        Assert.Same(first, library.Bookmarks[0]);
        Assert.Equal("Only the second", library.Bookmarks[1].Title);
        Assert.False(library.RemoveBookmark(second));
        Assert.Equal(2, library.Bookmarks.Count);
    }
}
