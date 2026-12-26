using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarkFolderMemoryTests
{
    private static Library Reopen(Library library) =>
        JsonSerializer.Deserialize<Library>(JsonSerializer.SerializeToUtf8Bytes(library))!;

    [Fact]
    public void NextBookmarkGoesToTheFolderPickedLast()
    {
        var work = new Library();
        var personal = new Library();
        var mark = Assert.IsType<Bookmark>(work.AddBookmark("First", "one.example"));
        Assert.Equal("", mark.Folder);
        work.AddBookmarkFolder("Reading");
        Assert.True(work.EditBookmark(mark, mark.Title, mark.Url, "Reading"));
        var back = Reopen(work);
        Assert.Equal("Reading", back.LastBookmarkFolder);
        Assert.Equal("Reading", back.AddBookmark("Second", "two.example")!.Folder);
        personal.LastBookmarkFolder = "Reading";
        Assert.Equal("", personal.LastBookmarkFolder);
        Assert.Equal("", personal.AddBookmark("Mine", "personal.example")!.Folder);
        var first = back.Bookmarks[0];
        Assert.True(back.EditBookmark(first, first.Title, first.Url, ""));
        Assert.Equal("", back.LastBookmarkFolder);
        back.LastBookmarkFolder = "Reading";
        Assert.Equal("", back.AddBookmark("Another title", first.Url)!.Folder);
        Assert.True(back.RemoveBookmarkFolder("Reading"));
        Assert.Equal("", back.LastBookmarkFolder);
        Assert.Equal("", back.AddBookmark("Third", "three.example")!.Folder);
    }

    [Fact]
    public void EachProfileRemembersItsOwn()
    {
        var work = new Library();
        var home = new Library();
        work.LastBookmarkFolder = work.AddBookmarkFolder("Work")!;
        home.LastBookmarkFolder = home.AddBookmarkFolder("Home")!;
        Assert.Equal("Work", Reopen(work).LastBookmarkFolder);
        Assert.Equal("Home", Reopen(home).LastBookmarkFolder);
        home.LastBookmarkFolder = "Work";
        Assert.Equal("", home.LastBookmarkFolder);
        Assert.Equal("Work", work.LastBookmarkFolder);
    }

    [Fact]
    public void BookmarkingATabBehindKeepsThatTabsPage()
    {
        var front = new Tab { Url = "https://front.example/", Title = "Front" };
        var behind = new Tab { Url = "https://behind.example/", Title = "Behind" };
        var space = new Workspace { Tabs = [front, behind], ActiveId = front.Id };
        var books = new Library();
        books.LastBookmarkFolder = books.AddBookmarkFolder("Reading")!;
        var draft = Assert.IsType<Bookmark>(books.BookmarkTarget(behind));
        Assert.Empty(books.Bookmarks);
        var saved = books.AddBookmark(draft.Title, draft.Url, draft.Folder);
        Assert.Equal(behind.Url, Assert.Single(books.Bookmarks).Url);
        Assert.Equal("Reading", draft.Folder);
        Assert.Same(saved, books.BookmarkTarget(behind));
        Assert.Equal(front.Id, space.ActiveId);
    }

    [Fact]
    public void AddressTypedInTheNewTabFieldIsTheOneKept()
    {
        var books = new Library();
        var below = new Tab { Url = "https://below.example/", Title = "Below" };
        var typed = Assert.IsType<Bookmark>(books.BookmarkTarget(below, "typed.example.org/path"));
        Assert.Equal("https://typed.example.org/path", typed.Url);
        Assert.Equal("typed.example.org", typed.Title);
        var kept = books.AddBookmark(typed.Title, typed.Url);
        Assert.Same(kept, books.BookmarkTarget(below, typed.Url));
        Assert.DoesNotContain(books.Bookmarks, page => page.Url == below.Url);
        Assert.Equal(below.Url, books.BookmarkTarget(below, "hotel deals")!.Url);
        Assert.Null(books.BookmarkTarget(null, "javascript:void(0)"));
        Assert.Null(books.BookmarkTarget(new Tab { Url = Address.Settings }));
    }
}
