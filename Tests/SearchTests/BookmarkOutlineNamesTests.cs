using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarkOutlineNamesTests
{
    [Fact]
    public void ShowingTheListKeepsEveryName()
    {
        var books = new Library();
        books.AddBookmark("Alpha", "alpha.example");
        books.AddBookmarkFolder("Reading");
        books.AddBookmark("Beta", "beta.example", "Reading");
        books.AddBookmark("Gamma", "gamma.example");
        var before = books.ExportBookmarks();
        for (var pass = 0; pass < 5; pass++)
        {
            books.ToggleBookmarkFolder("Reading");
            var roots = books.BookmarkTree();
            Assert.Equal(["Alpha", "Reading", "Gamma"], roots.Select(node => node.Label));
            Assert.Equal("Beta", Assert.Single(roots[1].Children).Label);
            Assert.Equal(["Alpha", "Beta", "Gamma"], books.MatchBookmarks("example").Select(node => node.Label));
        }
        Assert.Equal(["Alpha", "Beta", "Gamma"], books.Bookmarks.Select(page => page.Title));
        Assert.Equal(before, books.ExportBookmarks());
    }
}
