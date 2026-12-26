using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class WebKitImportTests : IDisposable
{
    private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-webkit-import-");
    public void Dispose() => scratch.Delete(recursive: true);

    [Fact]
    public void SafariHistoryKeepsTheLatestTitleAndTimeForEachPage()
    {
        if (!OperatingSystem.IsWindows()) return;
        var path = Path.Combine(scratch.FullName, "History.db");
        ZenImportTests.WithDatabase(path, """
            CREATE TABLE history_items (id INTEGER PRIMARY KEY, url TEXT, visit_count INTEGER);
            CREATE TABLE history_visits (id INTEGER PRIMARY KEY, history_item INTEGER, visit_time REAL, title TEXT);
            INSERT INTO history_items VALUES (1, 'https://often.example/', 7), (2, 'https://once.example/', 1);
            INSERT INTO history_visits VALUES (1, 1, 780000000.5, 'Old title'), (2, 1, 790000000.0, 'New title'),
                (3, 2, 785000000.25, 'Once');
            """, true, () =>
        {
            var places = ImportHistory.Read(path);
            Assert.Equal(["New title", "Once"], places.Select(page => page.Title));
            Assert.Equal(new Visit("New title", "https://often.example/",
                DateTimeOffset.FromUnixTimeSeconds(790000000 + 978307200), 7), places[0]);
            Assert.Equal(DateTimeOffset.FromUnixTimeSeconds(785000000 + 978307200).AddMilliseconds(250), places[1].At);
        });
    }

    [Fact]
    public void OrionHistoryOrdersWrittenAndNumericAppleTimestampsTogether()
    {
        if (!OperatingSystem.IsWindows()) return;
        var path = Path.Combine(scratch.FullName, "history");
        ZenImportTests.WithDatabase(path, """
            CREATE TABLE history_items (ID INTEGER PRIMARY KEY, URL TEXT, TITLE TEXT, VISIT_COUNT INTEGER, LAST_VISIT_TIME);
            INSERT INTO history_items VALUES (1, 'https://old.example/', 'Old', 3, 700000000);
            INSERT INTO history_items VALUES (2, 'https://new.example/', 'New', 1, '2026-11-01 10:00:00');
            INSERT INTO history_items VALUES (3, 'file:///local', 'File', 9, 800000000);
            """, false, () =>
        {
            var places = ImportHistory.Read(path);
            Assert.Equal(["https://new.example/", "https://old.example/"], places.Select(page => page.Url));
            Assert.Equal(DateTimeOffset.FromUnixTimeSeconds(700000000 + 978307200), places[1].At);
            Assert.Equal("New", Assert.Single(ImportHistory.Read(path, limit: 1)).Title);
        });
    }

    [Fact]
    public void OrionWrittenDates()
    {
        var stamp = new DateTimeOffset(2026, 11, 1, 10, 0, 0, TimeSpan.Zero);
        Assert.Equal(stamp, ImportHistory.WebKitDate("2026-11-01T10:00:00Z"));
        Assert.Equal(stamp, ImportHistory.WebKitDate("2026-11-01T11:00:00+01:00"));
        Assert.Equal(stamp, ImportHistory.WebKitDate("2026-11-01 10:00:00"));
        Assert.Equal(stamp.AddMilliseconds(120), ImportHistory.WebKitDate("2026-11-01 10:00:00.120"));
        Assert.Null(ImportHistory.WebKitDate("0.0"));
        Assert.Null(ImportHistory.WebKitDate("yesterday"));
    }
}
