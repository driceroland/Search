using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ManualBookmarkTests
{
    private static Library Reopen(Library library) =>
        JsonSerializer.Deserialize<Library>(JsonSerializer.SerializeToUtf8Bytes(library))!;

    [Fact]
    public void SavesTheTypedAddressAndName()
    {
        var books = new Library();
        var original = Assert.IsType<Bookmark>(books.AddBookmark(" Original address ", " http://example.com/go?next=%2Fkeep#section\n"));
        Assert.Equal("Original address", original.Title);
        Assert.Equal("http://example.com/go?next=%2Fkeep#section", original.Url);
        Assert.Equal(original, Assert.Single(Reopen(books).Bookmarks));
    }

    [Fact]
    public void AnUnnamedBookmarkUsesItsAddressAndAnExistingBookmarkKeepsItsPlace()
    {
        var books = new Library();
        Assert.Equal("Reading", books.AddBookmarkFolder("Reading"));
        var named = Assert.IsType<Bookmark>(books.AddBookmark(" \n", "example.com/reference", "Reading"));
        Assert.Equal("example.com/reference", named.Title);
        Assert.Equal("https://example.com/reference", named.Url);
        Assert.Same(named, books.AddBookmark("Another", named.Url));
        Assert.Equal("Reading", named.Folder);
        Assert.Equal(books.Bookmarks, Reopen(books).Bookmarks);
    }

    [Fact]
    public void InvalidAddressesAreNotSaved()
    {
        var books = new Library();
        var kept = Assert.IsType<Bookmark>(books.AddBookmark("Kept", "example.com"));
        foreach (var address in new[] { "", "two words", "https://", "http:///missing-host", "javascript:void(0)", "file:///test" })
        {
            Assert.Null(books.AddBookmark("Invalid", address));
            Assert.False(books.EditBookmark(kept, "Changed", address, ""));
        }
        Assert.Same(kept, Assert.Single(books.Bookmarks));
    }
}
