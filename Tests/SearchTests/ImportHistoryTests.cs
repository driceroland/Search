using System.IO.Compression;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ImportHistoryTests : IDisposable
{
    private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-import-history-");
    private static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1_750_000_000);
    private string At(string name) => Path.Combine(scratch.FullName, name);
    public void Dispose() => scratch.Delete(recursive: true);

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void ChromiumKeepsOnlyVisibleVisitedWebPagesWithWindowsMicroseconds(bool wal)
    {
        if (!OperatingSystem.IsWindows()) return;
        var path = At("History");
        ZenImportTests.WithDatabase(path, """
            CREATE TABLE urls (url TEXT, title TEXT, visit_count INTEGER, last_visit_time INTEGER, hidden INTEGER);
            INSERT INTO urls VALUES ('https://first.example/one', 'First', 5, 13344473600123456, 0);
            INSERT INTO urls VALUES ('https://seen.example/', NULL, 1, 0, 0);
            INSERT INTO urls VALUES ('https://hidden.example/', 'Hidden', 8, 13344473600000000, 1);
            INSERT INTO urls VALUES ('https://never.example/', 'Never', 0, 13344473600000000, 0);
            INSERT INTO urls VALUES ('file:///local', 'Local', 1, 13344473600000000, 0);
            INSERT INTO urls VALUES ('chrome://settings', 'Settings', 1, 13344473600000000, 0);
            """, wal, () =>
        {
            var visits = ImportHistory.Read(path, Now);
            Assert.Equal(2, visits.Length);
            Assert.Equal(new Visit("", "https://seen.example/", Now), visits[0]);
            Assert.Equal(new Visit("First", "https://first.example/one",
                DateTimeOffset.FromUnixTimeSeconds(1_700_000_000).AddTicks(1234560), 5), visits[1]);
            var library = new Library();
            Assert.Equal(2, library.ImportHistory(visits));
            Assert.Equal(0, library.ImportHistory(ImportHistory.Read(path, Now)));
            Assert.Equal(5, Assert.Single(library.History, page => page.Title == "First").Count);
        });
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void GeckoUsesUnixMicrosecondsAndSkipsNullDatesAndUnvisitedRows(bool wal)
    {
        if (!OperatingSystem.IsWindows()) return;
        var path = At("places.sqlite");
        ZenImportTests.WithDatabase(path, """
            CREATE TABLE moz_places (url TEXT, title TEXT, visit_count INTEGER, last_visit_date INTEGER, hidden INTEGER);
            INSERT INTO moz_places VALUES ('https://zen.example/', 'Zen', 9, 1700000000000001, 0);
            INSERT INTO moz_places VALUES ('https://hidden.example/', 'Hidden', 7, 1700000000000002, 1);
            INSERT INTO moz_places VALUES ('https://none.example/', 'No time', 10, NULL, 0);
            INSERT INTO moz_places VALUES ('https://unvisited.example/', 'None', 0, 1700000000000003, 0);
            INSERT INTO moz_places VALUES ('about:blank', 'Blank', 1, 1700000000000004, 0);
            """, wal, () =>
        {
            var visit = Assert.Single(ImportHistory.Read(path, Now));
            Assert.Equal(new Visit("Zen", "https://zen.example/", DateTimeOffset.FromUnixTimeSeconds(1_700_000_000)
                .AddTicks(10), 9), visit);
        });
    }

    [Fact]
    public void MultiProfileDatabaseLimitAppliesAcrossProfilesAndRepeatedFilesAreReadOnce()
    {
        if (!OperatingSystem.IsWindows()) return;
        var first = At("First.sqlite");
        var second = At("Second.sqlite");
        const string schema = """
            CREATE TABLE moz_places (url TEXT, title TEXT, visit_count INTEGER, last_visit_date INTEGER, hidden INTEGER);
            """;
        ZenImportTests.WithDatabase(first, schema + """
            INSERT INTO moz_places VALUES ('https://first.example/', 'First', 1, 30, 0);
            INSERT INTO moz_places VALUES ('https://third.example/', 'Third', 1, 10, 0);
            """, true, () =>
            ZenImportTests.WithDatabase(second, schema + """
                INSERT INTO moz_places VALUES ('https://second.example/', 'Second', 1, 20, 0);
                """, false, () =>
            {
                var visits = ImportHistory.ReadMany([second, first, first], Now, limit: 2);
                Assert.Equal(["First", "Second"], visits.Select(page => page.Title));
            }));
    }

    [Fact]
    public void SearchExportAndSafariZipCombineAllProfilesWithoutExtractingFiles()
    {
        var path = At("Browser data.zip");
        using (var zip = ZipFile.Open(path, ZipArchiveMode.Create))
        {
            void Write(string name, string text)
            {
                using var output = new StreamWriter(zip.CreateEntry(name).Open());
                output.Write(text);
            }
            const string history = """
                {"metadata":{"data_type":"history"},"history":[
                  {"url":"https://safari.example/","title":"Safari","time_usec":1700000000000123,"visits_count":4},
                  {"url":"https://redirect.example/","destination_url":"https://other.example/"},
                  {"url":"https://failed.example/","latest_visit_was_load_failure":true},
                  {"url":"file:///local"}
                ]}
                """;
            Write("Maison/Historique.json", history);
            Write("Work/History.json", history.Replace("safari.example", "work.example").Replace("Safari", "Work"));
            Write("metadata.json", """{"metadata":{"data_type":"downloads"}}""");
            Write("Broken.json", "{");
            Write("Work/Old/History.json", history);
            Write(".hidden/History.json", history);
            Write("Other.csv", history);
        }
        var exported = At("Search History.json");
        HistoryExport.Write(exported, new[] { new Visit("Search", "https://search.example/", Now) });
        var rows = ImportHistory.ReadMany([path, exported], Now, limit: 1);
        Assert.Equal(["Search", "Safari", "Work"], rows.Select(page => page.Title));
        Assert.Equal(4, rows[1].Count);
        Assert.Equal(DateTimeOffset.FromUnixTimeSeconds(1_700_000_000).AddTicks(1230), rows[1].At);
        Assert.Equal(2, scratch.GetFileSystemInfos().Length);
    }

    [Fact]
    public void ExportFolderReadsOnlyTheRootAndItsImmediateVisibleChildren()
    {
        var work = scratch.CreateSubdirectory("Work");
        void Export(DirectoryInfo folder, string title) => HistoryExport.Write(Path.Combine(folder.FullName, "History.json"),
            new[] { new Visit(title, "https://example.com/" + title, Now) });
        Export(scratch, "Root");
        Export(work, "Work");
        Export(work.CreateSubdirectory("Old"), "Old");
        Export(scratch.CreateSubdirectory(".Hidden"), "Hidden");
        File.WriteAllText(At("Unrelated.json"), "{}");
        Assert.Equal(["Root", "Work"], ImportHistory.Read(scratch.FullName).Select(page => page.Title));
    }

    [Fact]
    public void InvalidSourcesAndCancellationLeaveExistingHistoryAlone()
    {
        var library = new Library();
        var original = new Visit("Original", "https://original.example/", Now);
        library.ImportHistory([original]);
        var file = At("not-history.json");
        File.WriteAllText(file, """{"history":[]}""");
        Assert.Throws<InvalidDataException>(() => library.ImportHistory(ImportHistory.Read(file)));
        Assert.Throws<OperationCanceledException>(() => ImportHistory.Read(At("absent.zip"),
            cancellation: new CancellationToken(true)));
        if (OperatingSystem.IsWindows())
            ZenImportTests.WithDatabase(At("other.db"), "CREATE TABLE unrelated (id INTEGER);", false, () =>
                Assert.Throws<InvalidDataException>(() => ImportHistory.Read(At("other.db"))));
        Assert.Equal(original, Assert.Single(library.History));
    }
}
