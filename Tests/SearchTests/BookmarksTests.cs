using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarksTests
{
    private static Library Reopen(Library library) =>
        JsonSerializer.Deserialize<Library>(JsonSerializer.SerializeToUtf8Bytes(library))!;

    [Fact]
    public void OldSitePathsInferFoldersAndKeepTheirPositionWhenLastChildMoves()
    {
        var books = JsonSerializer.Deserialize<Library>("""
            {"Bookmarks":[
              {"Title":"First","Url":"https://first.example/"},
              {"Title":"Inner","Url":"https://inside.example/","Folder":"Work / Deep"},
              {"Title":"Last","Url":"https://last.example/"}
            ]}
            """)!;
        var inside = books.Bookmarks[1];
        Assert.Equal(["First", "Work", "Last"], books.BookmarkTree().Select(node => node.Label));
        Assert.Equal(["Work", "Work / Deep"], books.BookmarkFolderPaths());
        Assert.True(books.MoveBookmark(inside, "", index: 0));
        var back = Reopen(books);
        Assert.Equal(["Inner", "First", "Work", "Last"], back.BookmarkTree().Select(node => node.Label));
        var deep = Assert.Single(back.BookmarkTree()[2].Children);
        Assert.Equal("Work / Deep", deep.Path);
        Assert.Empty(deep.Children);
    }

    [Fact]
    public void EmptyEditedTitlesRemainIconOnlyWhileListsShowReadableAddresses()
    {
        var books = new Library();
        var mark = Assert.IsType<Bookmark>(books.AddBookmark("Saved", "https://www.example.com/read"));
        Assert.True(books.EditBookmark(mark, " \n", mark.Url, ""));
        var reopened = Reopen(books);
        var page = Assert.Single(reopened.Bookmarks);
        Assert.True(page.Unnamed);
        Assert.Equal("", page.Title);
        Assert.Equal("example.com/read", page.Label);
        Assert.Equal(page.Label, Assert.Single(reopened.BookmarkTree()).Label);
        Assert.True(Assert.Single(Library.ImportBookmarks(reopened.ExportBookmarks())).Unnamed);
    }

    [Fact]
    public void FolderEditsPropagateToChildrenAndOpenStateWithoutTouchingSimilarNames()
    {
        var books = new Library();
        foreach (var name in new[] { "Job", "Jobs", "Archive" }) books.AddBookmarkFolder(name);
        books.AddBookmarkFolder("Notes", "Job");
        books.AddBookmark("Site", "example.org", "Job / Notes");
        books.AddBookmark("Other", "other.example", "Jobs");
        books.LastBookmarkFolder = "Job / Notes";
        Assert.True(books.ToggleBookmarkFolder("Job"));
        Assert.True(books.ToggleBookmarkFolder("Job / Notes"));
        Assert.True(books.ToggleBookmarkFolder("Jobs"));
        Assert.False(books.MoveBookmarkFolder("Job", "Job / Notes"));
        Assert.False(books.MoveBookmarkFolder("Job", "Job"));
        Assert.False(books.RenameBookmarkFolder("Job", "  "));
        Assert.True(books.RenameBookmarkFolder("Job", "Work"));
        Assert.True(books.MoveBookmarkFolder("Work", "Archive"));
        var back = Reopen(books);
        Assert.Equal("Archive / Work / Notes", back.LastBookmarkFolder);
        Assert.Equal(back.LastBookmarkFolder, Assert.Single(back.Bookmarks, b => b.Title == "Site").Folder);
        Assert.True(back.ExpandedBookmarkFolders.SetEquals(["Jobs", "Archive / Work", "Archive / Work / Notes"]));
        Assert.True(back.RemoveBookmarkFolder("Archive"));
        Assert.Equal("Other", Assert.Single(back.Bookmarks).Title);
        Assert.Equal("", back.LastBookmarkFolder);
        Assert.Equal("Jobs", Assert.Single(back.ExpandedBookmarkFolders));
        Assert.False(back.ToggleBookmarkFolder("Jobs"));
        Assert.Empty(back.ExpandedBookmarkFolders);
    }

    [Fact]
    public void DragIndicesAreCountedBeforeRemovingTheSelectedRow()
    {
        var books = new Library();
        var first = Assert.IsType<Bookmark>(books.AddBookmark("A", "a.example"));
        books.AddBookmarkFolder("B");
        books.AddBookmark("C", "c.example");
        Assert.True(books.MoveBookmark(first, "", 1));
        Assert.Equal(["A", "B", "C"], books.BookmarkTree().Select(node => node.Label));
        Assert.True(books.MoveBookmark(first, "", 3));
        Assert.True(books.MoveBookmarkFolder("B", "", 2));
        Assert.Equal(["C", "B", "A"], books.BookmarkTree().Select(node => node.Label));
        Assert.False(books.MoveBookmark(first, "Missing"));
        Assert.False(books.MoveBookmarkFolder("B", "Missing"));
    }

    [Fact]
    public void LooseNetscapeMarkupLiftsOnlyTopToolbarAndRejectsUnsafeSchemes()
    {
        const string html = """
            <DL><p><H3 PERSONAL_TOOLBAR_FOLDER=true>Toolbar</h3><dl>
            <A HREF=HTTPS://site.example/Case?a=1&amp;b=2><b>One</b> &#x2605; &amp;lt;</A>
            <A HREF='javascript:alert()'>Skipped</A><a href='file:///not-local'>Skipped</a>
            <H3 personal_toolbar_folder="TRUE">Still nested</H3><dl>
            <A data-href="https://wrong.test/" HREF='https://right.example/'>Two</a>
            """;
        var pages = Library.ImportBookmarks(html).ToArray();
        _ = Library.ParseBookmarksHtml(html, out var dropped);
        Assert.Equal(2, dropped);
        Assert.Equal(2, pages.Length);
        Assert.Equal(new Bookmark("One ★ &lt;", "https://site.example/Case?a=1&b=2"), pages[0]);
        Assert.Equal(new Bookmark("Two", "https://right.example/", "Still nested"), pages[1]);
    }

    [Fact]
    public void NamedImportsRespectTheOriginalSourceAndReconcileEditsMadeDuringParsing()
    {
        var books = new Library();
        var chromium = Library.ParseBookmarksHtml("<dl><a href='https://work.example/'>Work</a></dl>");
        Assert.Equal(1, books.MergeBookmarks(chromium, "Chromium"));
        var gecko = Library.ParseBookmarksHtml("<dl><a href='https://home.example/'>Home</a></dl>");
        var first = Assert.Single(books.Bookmarks);
        Assert.True(books.EditBookmark(first, "My changes", first.Url, ""));
        Assert.Equal(1, books.MergeBookmarks(gecko, "Firefox"));
        Assert.Equal(0, books.MergeBookmarks(gecko, "Firefox"));
        Assert.Equal(0, books.MergeBookmarks(chromium, "Chromium"));
        Assert.Equal(["My changes", "Home"], books.Bookmarks.Select(b => b.Title));
        Assert.Equal(["", "Firefox"], books.Bookmarks.Select(b => b.Folder));
    }

    [Fact]
    public void ReplacementDropsFormerBookmarksAndFoldersOnlyForAValidExport()
    {
        var books = new Library();
        books.AddBookmarkFolder("Old");
        books.AddBookmark("Before", "before.example", "Old");
        books.LastBookmarkFolder = "Old";
        books.ToggleBookmarkFolder("Old");
        Assert.Throws<InvalidDataException>(() => books.ReplaceBookmarksHtml("<html>wrong file</html>"));
        Assert.Throws<InvalidDataException>(() => books.ReplaceBookmarksHtml("<dl><a href='file:///local'>Local</a></dl>"));
        Assert.Equal("Before", Assert.Single(books.Bookmarks).Title);
        Assert.Equal(1, books.ReplaceBookmarksHtml("<dl><a href=https://after.example/>After</a></dl>"));
        Assert.Equal("After", Assert.Single(books.Bookmarks).Title);
        Assert.Empty(books.BookmarkFolders);
        Assert.Empty(books.ExpandedBookmarkFolders);
        Assert.Equal("", books.LastBookmarkFolder);
    }

    [Fact]
    public void LargeImportedMenusReuseRowsAndNoticeSameCountChangesFromExistingCallers()
    {
        var books = new Library();
        var rows = string.Concat(Enumerable.Range(1, 10000).Select(i => $"<a href='https://large.test/{i}'>Page {i}</a>"));
        Assert.Equal(10000, books.MergeBookmarksHtml("<dl><h3>Many</h3><dl>" + rows));
        var original = Assert.Single(books.BookmarkTree());
        Assert.Equal(10000, original.Children.Count);
        Assert.Same(original, Assert.Single(books.BookmarkTree()));
        books.Bookmarks[^1] = books.Bookmarks[^1] with { Title = "Changed" };
        var updated = Assert.Single(books.BookmarkTree());
        Assert.Equal("Page 10000", original.Children[^1].Label);
        Assert.Equal("Changed", updated.Children[^1].Label);
        Assert.Equal("Changed", Library.ImportBookmarks(books.ExportBookmarks()).Last().Title);
    }

    [Fact]
    public void ExcessiveNestingFlattensIntoTheLastAllowedFolder()
    {
        var books = new Library();
        string opening = string.Concat(Enumerable.Repeat("<h3>Level</h3><dl>", 500));
        Assert.Equal(1, books.MergeBookmarksHtml(opening + "<a href=https://deep.example/>Safe</a>"));
        Assert.Equal(64, books.BookmarkFolderPaths().Count);
        Assert.Equal("Safe", Assert.Single(Library.ImportBookmarks(books.ExportBookmarks())).Title);
    }

    [Fact]
    public void HomeGridTakesOnlyImmediateChildrenAndSearchUsesAllWordsAcrossNameAndAddress()
    {
        var books = new Library();
        books.AddBookmarkFolder("Home");
        books.AddBookmarkFolder("Projects", "Home");
        books.AddBookmark("Search Browser", "docs.example", "Home / Projects");
        books.AddBookmark("One", "one.example", "Home");
        books.AddBookmark("Two", "two.example", "Home");
        Assert.Equal("One", Assert.Single(books.HomeBookmarks(1)).Title);
        Assert.Equal(["One", "Two"], books.HomeBookmarks().Select(page => page.Title));
        Assert.Equal("Search Browser", Assert.Single(books.MatchBookmarks("DOCS search")).Label);
        Assert.True(Assert.Single(books.MatchBookmarks("projects")).IsFolder);
        Assert.Empty(books.MatchBookmarks("  "));
    }
}
