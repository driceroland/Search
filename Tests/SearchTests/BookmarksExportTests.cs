using System.IO.Compression;
using System.Text;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarksExportTests : IDisposable
{
    private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-bookmarks-export-");
    public void Dispose() => scratch.Delete(recursive: true);
    private string At(params string[] parts) => Path.Combine([scratch.FullName, .. parts]);

    private static Library Reopen(Library library) =>
        JsonSerializer.Deserialize<Library>(JsonSerializer.SerializeToUtf8Bytes(library))!;

    [Fact]
    public void ExportMatchesBrowserFormatAndReturnsInTreeOrderIncludingEmptyFolders()
    {
        var books = new Library();
        books.AddBookmark("Mail", "mail.example.com");
        books.AddBookmarkFolder("Work & <Play>");
        books.AddBookmark("Docs \"quoted\"", "https://docs.example.com/?a=1&b=2", "Work & <Play>");
        books.AddBookmarkFolder("Inner", "Work & <Play>");
        books.AddBookmark("Deep", "https://deep.example.com/x#y", "Work & <Play> / Inner");
        books.AddBookmarkFolder("Empty", "Work & <Play>");
        books.AddBookmark("Café ☕︎", "https://cafe.example.com/menu?q=%C3%BC");
        var html = books.ExportBookmarks();
        Assert.StartsWith("<!DOCTYPE NETSCAPE-Bookmark-file-1>", html);
        Assert.Contains("<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">", html);
        Assert.Contains("<DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">Bookmarks bar</H3>", html);
        Assert.Contains("HREF=\"https://docs.example.com/?a=1&amp;b=2\"", html);
        Assert.Contains(">Work &amp; &lt;Play&gt;</H3>", html);
        Assert.Equal(html.Split("<DL><p>").Length, html.Split("</DL><p>").Length);
        var restored = new Library();
        Assert.Equal(4, restored.MergeBookmarksHtml(html));
        Assert.Equal(books.Bookmarks, restored.Bookmarks);
        Assert.Equal(books.BookmarkFolders, restored.BookmarkFolders);
        Assert.Equal(html, restored.ExportBookmarks());
        Assert.Equal(0, restored.MergeBookmarksHtml(html));
        Assert.Equal(html, Reopen(restored).ExportBookmarks());
        Assert.Empty(Library.ImportBookmarks(new Library().ExportBookmarks()));
    }

    [Fact]
    public void ConfirmationNamesSkippedLinksBeforeReplacing()
    {
        Assert.Contains("recovery copy", BookmarksExport.ReplacingDetail(0));
        Assert.DoesNotContain("links", BookmarksExport.ReplacingDetail(0));
        Assert.Contains("1 link in the file isn't a web address", BookmarksExport.ReplacingDetail(1));
        Assert.Contains("3 links in the file aren't web addresses", BookmarksExport.ReplacingDetail(3));
    }

    [Fact]
    public void SameNameSiblingsKeepDistinctChildrenAndLabelsAfterImportReopenAndUndo()
    {
        const string html = """
            <dl>
              <h3>Reading</h3><dl><a href='https://left.example/'>Left</a></dl>
              <a href='https://between.example/'>Between</a>
              <h3>Reading</h3><dl>
                <h3>Notes / Books</h3><dl></dl>
                <h3>Notes / Books</h3><dl><a href='https://right.example/'>Right</a></dl>
              </dl>
              <h3>Reading (2)</h3><dl><a href='https://literal.example/'>Literal suffix</a></dl>
            </dl>
            """;
        var books = new Library();
        Assert.Equal(4, books.MergeBookmarksHtml(html));
        var back = Reopen(books);
        var roots = back.BookmarkTree();
        Assert.Equal(["Reading", "Between", "Reading", "Reading (2)"], roots.Select(node => node.Label));
        Assert.Equal("Left", Assert.Single(roots[0].Children).Label);
        Assert.Equal(["Notes / Books", "Notes / Books"], roots[2].Children.Select(node => node.Label));
        Assert.Empty(roots[2].Children[0].Children);
        Assert.Equal("Right", Assert.Single(roots[2].Children[1].Children).Label);
        Assert.Equal("Literal suffix", Assert.Single(roots[3].Children).Label);
        Assert.Equal(5, back.BookmarkFolderPaths().Distinct().Count());
        var exported = back.ExportBookmarks();
        Assert.Equal(0, back.MergeBookmarksHtml(exported));
        Assert.Equal(exported, back.ExportBookmarks());
        var other = new Library();
        Assert.Equal(4, other.MergeBookmarksHtml(exported));
        Assert.Equal(exported, other.ExportBookmarks());
        var archive = new BookmarksExport(scratch.FullName, "Default");
        archive.Replace(back, Read("Replacement"));
        archive.Undo(back);
        Assert.Equal(exported, back.ExportBookmarks());
    }

    [Fact]
    public void ReorderingMovingAndDeletingAnIdenticalSiblingPreservesTheOtherFoldersState()
    {
        var books = new Library();
        var first = books.AddBookmarkFolder("Reading")!;
        var second = books.AddBookmarkFolder("Reading")!;
        Assert.NotEqual(first, second);
        books.AddBookmark("Left", "left.example", first);
        books.AddBookmark("Right", "right.example", second);
        books.LastBookmarkFolder = second;
        books.ToggleBookmarkFolder(second);
        Assert.True(books.MoveBookmarkFolder(second, "", 0));
        Assert.Equal(second, books.BookmarkTree()[0].Path);
        Assert.True(books.RemoveBookmarkFolder(first));
        var back = Reopen(books);
        Assert.Equal(second, back.LastBookmarkFolder);
        Assert.Equal(second, Assert.Single(back.ExpandedBookmarkFolders));
        var folder = Assert.Single(back.BookmarkTree());
        Assert.Equal("Reading", folder.Label);
        Assert.Equal("Right", Assert.Single(folder.Children).Label);
        var outer = back.AddBookmarkFolder("Outer")!;
        back.AddBookmarkFolder("Reading", outer);
        Assert.True(back.MoveBookmarkFolder(second, outer));
        var moved = Assert.Single(back.BookmarkTree()).Children[1];
        Assert.Equal("Reading", moved.Label);
        Assert.Equal(moved.Path, back.LastBookmarkFolder);
        Assert.Equal("Right", Assert.Single(moved.Children).Label);
        Assert.True(back.RenameBookmarkFolder(moved.Path, "News / Daily"));
        Assert.Equal("News / Daily", Assert.Single(back.BookmarkTree()).Children[1].Label);
        Assert.Contains(">News / Daily</H3>", back.ExportBookmarks());
    }

    private BookmarksExport.Import Read(string title)
    {
        var path = At("Search Bookmarks.html");
        File.WriteAllText(path, $"<dl><a href='https://after.example/'>{title}</a></dl>");
        return BookmarksExport.Read(path);
    }

    [Fact]
    public void FileNameOnlyUsesTheProfileLabelWhenSeveralArePresent()
    {
        Assert.Equal("Search Bookmarks.html", BookmarksExport.FileName("Work", false));
        Assert.Equal("Search Bookmarks (Work).html", BookmarksExport.FileName("Work", true));
        Assert.Equal("Search Bookmarks (Work-Home).html", BookmarksExport.FileName("Work/Home", true));
    }

    [Fact]
    public void WritingOverAnEarlierExportKeepsEmptyFoldersAndNeverIncludesOtherProfileData()
    {
        var books = new Library { History = [new("Private data", "https://history.example/", DateTimeOffset.UtcNow)] };
        books.AddBookmarkFolder("Empty");
        books.AddBookmark("Mail", "mail.example");
        var path = At("Mine.html");
        File.WriteAllText(path, "old file");
        Assert.Equal(1, BookmarksExport.Write(books, path));
        var incoming = BookmarksExport.Read(path);
        Assert.Equal("Mine", incoming.Source);
        Assert.Equal(1, incoming.Count);
        Assert.Equal(["Empty", "Mail"], incoming.Roots.Select(n => n.Label));
        Assert.DoesNotContain("history.example", File.ReadAllText(path));
        Assert.Single(scratch.GetFiles());
    }

    [Fact]
    public void ReplacingKeepsFiveNewestCopiesAndRestoresEvenTheOldestBeforeRetiringIt()
    {
        var archive = new BookmarksExport(scratch.FullName, "Default");
        var library = new Library();
        library.AddBookmark("Before", "before.example");
        Assert.Equal(1, archive.Replace(library, Read("First")));
        var first = Assert.Single(archive.Copies());
        Assert.StartsWith("bookmarks.", first.FileName);
        Assert.Contains("Before", File.ReadAllText(At("Backups", first.FileName)));
        for (var n = 0; n < 7; n++) archive.Replace(library, Read($"Next {n}"));
        var copies = archive.Copies();
        Assert.Equal(5, copies.Count);
        Assert.False(File.Exists(At("Backups", first.FileName)));
        Assert.True(copies.Zip(copies.Skip(1)).All(pair => pair.First.SavedAt > pair.Second.SavedAt));
        Assert.Contains("Next 5", File.ReadAllText(At("Backups", copies[0].FileName)));
        Assert.Equal("Next 6", Assert.Single(library.Bookmarks).Title);
        Assert.Equal(1, archive.Restore(library, copies[^1]));
        Assert.Equal("Next 1", Assert.Single(library.Bookmarks).Title);
        Assert.False(File.Exists(At("Backups", copies[^1].FileName)));
        Assert.Equal(1, archive.Undo(library));
        Assert.Equal("Next 6", Assert.Single(library.Bookmarks).Title);
        Assert.Equal(BookmarksExport.MaximumCopies, archive.Copies().Count);
    }

    [Fact]
    public void UndoRestoresOnlyBookmarksAndTheirProfileFolderState()
    {
        var archive = new BookmarksExport(scratch.FullName, "Profile-1");
        var library = new Library { BookmarkImportSource = "Before" };
        library.AddBookmarkFolder("Work");
        library.AddBookmarkFolder("Empty", "Work");
        library.LastBookmarkFolder = "Work";
        library.ToggleBookmarkFolder("Work");
        library.AddBookmark("First", "first.example");
        var prior = library.ExportBookmarks();
        library.History.Add(new("Unrelated", "https://hidden.example/", DateTimeOffset.UtcNow));
        archive.Replace(library, Read("New"));
        Assert.Empty(library.ExpandedBookmarkFolders);
        Assert.Equal("", library.LastBookmarkFolder);
        Assert.Equal("Search Bookmarks", library.BookmarkImportSource);
        var copy = Assert.Single(archive.Copies());
        Assert.DoesNotContain("hidden.example", File.ReadAllText(At("Backups", copy.FileName)));
        library.History.Clear();
        var reopened = new BookmarksExport(scratch.FullName, "Profile-1");
        Assert.Equal(1, reopened.Undo(library));
        Assert.Equal(prior, library.ExportBookmarks());
        Assert.Empty(library.History);
        Assert.Equal("Work", Assert.Single(library.ExpandedBookmarkFolders));
        Assert.Equal("Work", library.LastBookmarkFolder);
        Assert.Equal("Before", library.BookmarkImportSource);
    }

    [Fact]
    public void NothingToKeepMakesNoBackupAndAnEmptyExportCannotClearExistingBookmarks()
    {
        var archive = new BookmarksExport(scratch.FullName, "Default");
        var library = new Library();
        Assert.Equal(1, archive.Replace(library, Read("New")));
        Assert.Empty(archive.Copies());
        var path = At("Empty.html");
        BookmarksExport.Write(new Library(), path);
        Assert.Equal(0, archive.Replace(library, BookmarksExport.Read(path)));
        Assert.Equal("New", Assert.Single(library.Bookmarks).Title);
        Assert.Throws<InvalidDataException>(() => archive.Undo(library));
        Assert.Empty(archive.Copies());
    }

    [Fact]
    public void CopiesAreIsolatedAndDeletingOneProfileLeavesAllOtherBackupsAlone()
    {
        var personal = new BookmarksExport(scratch.FullName, "Default");
        var work = new BookmarksExport(scratch.FullName, "Profile-1");
        var library = new Library();
        library.AddBookmarkFolder("Empty folder");
        work.Replace(library, Read("Work"));
        personal.Replace(library, Read("Personal"));
        var kept = Assert.Single(work.Copies());
        var own = Assert.Single(personal.Copies());
        Assert.Throws<InvalidDataException>(() => personal.Restore(library, kept));
        Assert.Throws<InvalidDataException>(() => personal.Restore(library, own with { FileName = "../other.json" }));
        Assert.Throws<ArgumentException>(() => new BookmarksExport(scratch.FullName, "../invalid"));
        var other = At("Backups", "bookmarks.unreadable-report.json");
        File.WriteAllText(other, "unrelated");
        personal.Forget();
        Assert.Empty(personal.Copies());
        Assert.True(File.Exists(other));
        Assert.Equal(kept, Assert.Single(work.Copies()));
        Assert.Equal(0, work.Restore(library, kept));
        Assert.Equal("Empty folder", Assert.Single(library.BookmarkFolderPaths()));
    }

    [Fact]
    public void InvalidBackupAndUnavailableBackupDirectoryCannotDestroyLiveData()
    {
        var archive = new BookmarksExport(scratch.FullName, "Default");
        var library = new Library();
        library.AddBookmark("Before", "before.example");
        File.WriteAllText(At("Backups"), "occupied");
        Assert.ThrowsAny<IOException>(() => archive.Replace(library, Read("New")));
        Assert.Equal("Before", Assert.Single(library.Bookmarks).Title);
        File.Delete(At("Backups"));
        archive.Replace(library, Read("New"));
        var copy = Assert.Single(archive.Copies());
        File.WriteAllText(At("Backups", copy.FileName), "{");
        Assert.Throws<InvalidDataException>(() => archive.Undo(library));
        Assert.Equal("New", Assert.Single(library.Bookmarks).Title);
        Assert.Equal(copy, Assert.Single(archive.Copies()));
    }

    [Fact]
    public void ReadsLatin1AndCountsNonWebLinksBeforeRequestingReplacement()
    {
        var path = At("Saved.htm");
        File.WriteAllBytes(path, Encoding.Latin1.GetBytes("""
            <dl><a href="https://cafe.example/">Café</a>
            <a href="javascript:alert(1)">Bookmarklet</a><a href="file:///notes.txt">Notes</a>
            <a href="http://also.example/">Also</a></dl>
            """));
        var incoming = BookmarksExport.Read(path);
        Assert.Equal(2, incoming.Count);
        Assert.Equal(2, incoming.Dropped);
        Assert.Equal("Café", incoming.Roots[0].Label);
        File.WriteAllText(path, "<html>Unrelated page</html>");
        Assert.Throws<InvalidDataException>(() => BookmarksExport.Read(path));
    }

    [Fact]
    public void ZipBookmarksAreReadInOrderWithoutExtractingAnyMember()
    {
        var path = At("Safari.zip");
        using (var zip = ZipFile.Open(path, ZipArchiveMode.Create))
        {
            void Member(string name, string text)
            {
                using var output = new StreamWriter(zip.CreateEntry(name).Open());
                output.Write(text);
            }
            Member("Travail/Signets.HTML", "<dl><a href='https://two.example/'>Deux</a></dl>");
            Member("Maison/Signets.htm", "<dl><a href='https://one.example/'>Un</a></dl>");
            Member("Maison/Notes.csv", "<dl><a href='https://ignored.example/'>Not a bookmark</a></dl>");
            Member("Other/history.json", "{}");
        }
        var incoming = BookmarksExport.Read(path);
        Assert.Equal("Safari", incoming.Source);
        Assert.Equal(["Un", "Deux"], incoming.Roots.Select(n => n.Label));
        Assert.Single(scratch.GetFileSystemInfos());
    }

    [Fact]
    public void ReadsLocalizedExportFolderInOrderAndCancelsWithoutChangingExistingBookmarks()
    {
        var export = Directory.CreateDirectory(At("Export Safari"));
        export.CreateSubdirectory("Maison");
        export.CreateSubdirectory("Travail/Deeper");
        File.WriteAllText(At(export.Name, "Travail", "Signets.HTML"), "<dl><a href='https://two.example/'>Deux</a></dl>");
        File.WriteAllText(At(export.Name, "Maison", "Signets.htm"),
            "<dl><a href='https://one.example/'>Un</a><a href='file:///local'>Local</a></dl>");
        File.WriteAllText(At(export.Name, "Travail", "Deeper", "Ignored.html"), "<dl><a href='https://ignored.example/'>Ignored</a></dl>");
        File.WriteAllText(At(export.Name, ".hidden.html"), "<dl><a href='https://hidden.example/'>Hidden</a></dl>");

        var parsed = BookmarksExport.Read(export.FullName);
        Assert.Equal(export.Name, parsed.Source);
        Assert.Equal(2, parsed.Count);
        Assert.Equal(1, parsed.Dropped);
        Assert.Equal(["Un", "Deux"], parsed.Roots.Select(row => row.Label));

        var library = new Library();
        library.AddBookmark("Original", "original.example");
        var before = library.ExportBookmarks();
        using var cancel = new CancellationTokenSource();
        Assert.Throws<OperationCanceledException>(() => library.MergeBookmarks(
            BookmarksExport.Read(export.FullName, cancel.Token, (_, _) => cancel.Cancel()).Roots, parsed.Source));
        Assert.Equal(before, library.ExportBookmarks());
    }
}
