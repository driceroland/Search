using System.IO.Compression;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ImportFileTests : IDisposable
{
    private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-import-bookmarks-");
    public void Dispose() => scratch.Delete(recursive: true);

    [Fact]
    public void BookmarksParserKeepsNetscapeFoldersAndDecodedTitles()
    {
        const string html = """
            <DL><p>
                <DT><H3 PERSONAL_TOOLBAR_FOLDER="true">Bookmarks Bar</H3><DL><p>
                    <DT><A HREF="https://example.com/?a=1&amp;b=2">A &amp; B</A>
                </DL><p>
                <DT><H3>Folder &amp; one</H3><DL><p>
                    <DT><A HREF="https://inside.example/">Nested</A>
                </DL><p>
            </DL>
            """;
        var roots = Library.ParseBookmarksHtml(html);
        Assert.Equal(["A & B", "Folder & one"], roots.Select(node => node.Label));
        Assert.Equal("https://example.com/?a=1&b=2", roots[0].Site!.Url);
        Assert.Equal("Nested", Assert.Single(roots[1].Children).Label);
    }

    [Fact]
    public void FolderReadsOnlyRootAndImmediateFilesInLexicographicOrder()
    {
        void Write(string name, string title)
        {
            var path = Path.Combine(scratch.FullName, name);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, $"<dl><a href='https://example.com/{title}'>{title}</a></dl>");
        }
        Write("a.html", "Root");
        Write("a/inside.htm", "Inside");
        Write("a-branch/inside.HTML", "Sibling");
        Write("a/deep/too-deep.html", "Deep");
        Write(".hidden.html", "Hidden");
        Write(".hidden-folder/hidden.html", "HiddenFolder");
        Write("not-bookmarks.csv", "Ignored");
        var first = BookmarksExport.Read(scratch.FullName);
        var second = BookmarksExport.Read(scratch.FullName);
        Assert.Equal(["Sibling", "Root", "Inside"], first.Roots.Select(n => n.Label));
        Assert.Equal(first.Roots.Select(n => n.Label), second.Roots.Select(n => n.Label));
        Assert.Equal(scratch.Name, first.Source);
    }

    [Fact]
    public void HtmlParserProgressCanCancelDuringRegexEnumeration()
    {
        var path = Path.Combine(scratch.FullName, "many.html");
        var text = "<dl>" + string.Concat(Enumerable.Range(1, 2000)
            .Select(i => $"<a href='https://example.com/{i}'>Bookmark {i}</a>")) + "</dl>";
        File.WriteAllText(path, text);
        using var cancellation = new CancellationTokenSource();
        int through = 0;
        Assert.Throws<OperationCanceledException>(() =>
            BookmarksExport.Read(path, cancellation.Token, (done, total) =>
            {
                Assert.Equal(text.Length, total);
                Assert.True(done >= through);
                through = done;
                if (done > 1000) cancellation.Cancel();
            }));
        Assert.InRange(through, 1001, text.Length - 1);
    }

    [Fact]
    public void ZipReadLeavesNoFilesAndOnlySafariHistoryMetadataNamesTheSource()
    {
        string Archive(string file, string metadata)
        {
            var path = Path.Combine(scratch.FullName, file);
            using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
            void Member(string name, string text)
            {
                using var output = new StreamWriter(zip.CreateEntry(name).Open());
                output.Write(text);
            }
            Member("history.json", metadata);
            Member("Profile/Signets.html", "<dl><a href='https://zip.example/'>From zip</a></dl>");
            Member("Profile/sub/hidden.html", "<dl><a href='https://nested.example/'>Deep</a></dl>");
            Member(".private/more.htm", "<dl><a href='https://hidden.example/'>Hidden</a></dl>");
            return path;
        }

        var safari = Archive("export.zip", """{"metadata":{"data_type":"history"},"history":[]}""");
        var plain = Archive("ordinary.zip", """{"metadata":{"data_type":"other"},"history":[]}""");
        Assert.Throws<OperationCanceledException>(() => BookmarksExport.Read(safari, new CancellationToken(true)));
        var found = BookmarksExport.Read(safari);
        Assert.Equal("From zip", Assert.Single(found.Roots).Label);
        Assert.Equal("Safari", found.Source);
        Assert.Equal("ordinary", BookmarksExport.Read(plain).Source);
        Assert.Equal(2, scratch.GetFileSystemInfos().Length);
    }

    [Fact]
    public void BookmarkMergeKeepsAConcurrentEditAndDeduplicates()
    {
        var library = new Library();
        var existing = library.AddBookmark("Original", "example.org")!;
        var incoming = Library.ParseBookmarksHtml("""
            <dl><a href='https://example.org/'>Original</a><a href='https://other.example/'>New</a></dl>
            """);
        Assert.True(library.EditBookmark(existing, "Live edit", existing.Url, ""));
        Assert.Equal(1, library.MergeBookmarks(incoming, "Imported file"));
        Assert.Equal(0, library.MergeBookmarks(incoming, "Imported file"));
        Assert.Equal(["Live edit", "New"], library.Bookmarks.Select(page => page.Title));
    }
}
