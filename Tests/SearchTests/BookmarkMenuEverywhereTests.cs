using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarkMenuEverywhereTests
{
    [Fact]
    public void MoveToOffersTheTopLevelOnlyInAFolder()
    {
        var books = new Library();
        books.AddBookmarkFolder("Reading");
        books.AddBookmark("Inside", "https://example.com/a", "Reading");
        books.AddBookmarkFolder("More", "Reading");
        books.AddBookmark("Top", "https://example.com/b");
        var roots = books.BookmarkTree();
        Assert.True(roots[0].Children[0].InFolder);
        Assert.True(roots[0].Children[1].InFolder);
        Assert.False(roots[1].InFolder);
        Assert.False(roots[0].InFolder);
    }

    [Fact]
    public void MovingFromAFilteredRowChangesTheSameBookmarkSeenInTheBar()
    {
        var books = new Library();
        books.AddBookmarkFolder("Reading");
        var child = books.AddBookmark("Inside", "example.com/a", "Reading");
        var fromManager = Assert.Single(books.MatchBookmarks("Inside"));
        var fromBar = Assert.Single(Assert.Single(books.BookmarkTree()).Children);
        Assert.Same(child, fromBar.Site);
        Assert.Same(fromManager.Site, fromBar.Site);
        Assert.True(books.MoveBookmark(fromManager.Site!, ""));
        var roots = books.BookmarkTree();
        Assert.Empty(roots[0].Children);
        Assert.Equal("Inside", roots[1].Label);
        Assert.False(roots[1].InFolder);
    }
}
