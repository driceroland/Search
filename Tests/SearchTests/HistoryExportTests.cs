using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HistoryExportTests
{
    private static readonly DateTimeOffset First = DateTimeOffset.FromUnixTimeSeconds(1_700_000_000);

    [Fact]
    public void TheFileIsSafarisShapeWithOneEntryPerPage()
    {
        var library = new Library();
        library.Record(new Tab { Url = "https://example.com/", Title = "Example" }, First);
        library.Record(new Tab { Url = "https://example.com/docs", Title = "Docs" }, First.AddMinutes(1));
        library.Record(new Tab { Url = "https://example.com/docs", Title = "Docs again" }, First.AddMinutes(2));
        var data = HistoryExport.Data(library.History);
        Assert.Equal(data, HistoryExport.Data(library.History.AsEnumerable().Reverse()));
        using var document = System.Text.Json.JsonDocument.Parse(data);
        var root = document.RootElement;
        Assert.Equal("history", root.GetProperty("metadata").GetProperty("data_type").GetString());
        Assert.Equal(1, root.GetProperty("metadata").GetProperty("version").GetInt32());
        var entries = root.GetProperty("history").EnumerateArray().ToDictionary(item => item.GetProperty("url").GetString()!);
        Assert.Equal(2, entries.Count);
        var docs = entries["https://example.com/docs"];
        Assert.Equal(2, docs.GetProperty("visits_count").GetInt32());
        Assert.Equal("Docs again", docs.GetProperty("title").GetString());
        Assert.Equal(1_700_000_120_000_000, docs.GetProperty("time_usec").GetInt64());
        Assert.Equal("Example", entries["https://example.com/"].GetProperty("title").GetString());
        Assert.Equal(3, entries["https://example.com/"].GetProperty("visits_count").GetInt32());
    }

    [Fact]
    public void WhatGoesOutComesBackInAndAnEmptyFileIsReadable()
    {
        var visit = new Visit("Round & \"Trip\" <ok> 日本語", "https://round.example/", First.AddTicks(110), 9);
        var path = Path.Combine(Path.GetTempPath(), $"search-history-{Guid.NewGuid():N}.json");
        try
        {
            Assert.Equal(1, HistoryExport.Write(path, new[] { visit }));
            var imported = HistoryExport.Read(path);
            Assert.Equal(visit, Assert.Single(imported));
            var library = new Library();
            Assert.Equal(1, library.ImportHistory(imported));
            Assert.Equal(0, library.ImportHistory(imported));
            Assert.Equal(9, Assert.Single(library.History).Count);
            Assert.Equal(0, HistoryExport.Write(path, Array.Empty<Visit>()));
            Assert.Empty(HistoryExport.Read(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void TwoHistoriesKeepTheLatestVisitAndLargestCount()
    {
        var first = new Visit("First", "https://example.com/docs/", First, 6);
        var latest = new Visit("Later", "https://example.com/docs#recent", First.AddMinutes(1));
        var exported = Assert.Single(HistoryExport.Entries(new[] { first }, new[] { latest }));
        Assert.Equal(latest.Url, exported.Url);
        Assert.Equal("Later", exported.Title);
        Assert.Equal(6, exported.VisitsCount);
        Assert.Equal(HistoryExport.Microseconds(latest.At), exported.TimeUsec);
    }

    [Fact]
    public void DatesAndProfileFilenamesAreBounded()
    {
        Assert.Equal(9_200_000_000_000_000_000, HistoryExport.Microseconds(1e300));
        Assert.Equal(-9_200_000_000_000_000_000, HistoryExport.Microseconds(-1e300));
        Assert.Equal(0, HistoryExport.Microseconds(double.NaN));
        Assert.Equal(1_000_000, HistoryExport.Microseconds(1));
        Assert.Equal("Search History.json", HistoryExport.FileName("Work", false));
        Assert.Equal("Search History (Work).json", HistoryExport.FileName("Work", true));
        Assert.Equal("Search History (a-b-c-d).json", HistoryExport.FileName(@"a/b:c\d", true));
    }

    [Fact]
    public void CredentialsHiddenHomesAndNonWebPagesNeverGoOut()
    {
        var library = new Library();
        library.Record(new Tab { Url = "https://user:secret@example.com/in", Title = "In" });
        library.Record(new Tab { Url = "https://private.example/", Title = "Secret", Private = true });
        library.Record(new Tab { Url = "file:///secret/local.html", Title = "File" });
        var data = HistoryExport.Data(library.History);
        var text = System.Text.Encoding.UTF8.GetString(data);
        Assert.DoesNotContain("secret", text, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("user@", text);
        Assert.Equal("https://example.com/in", Assert.Single(HistoryExport.Parse(data)).Url);
        Assert.DoesNotContain("secret", System.Text.Json.JsonSerializer.Serialize(library));
    }

    [Fact]
    public void ImportDropsRedirectsFailedLoadsInvalidPagesAndPrivateData()
    {
        var visits = HistoryExport.Parse("""
            {"metadata":{"data_type":"history"},"history":[
            {"url":"https://name:secret@example.com/ok","title":"OK","time_usec":0,"visits_count":-8},
            {"url":"https://example.com/redirect","destination_url":"https://target.example/"},
            {"url":"https://example.com/failed","latest_visit_was_load_failure":true},
            {"url":"javascript:alert(1)"},{"url":"file:///local"},{"url":"about:blank"},{"url":"oops"},
            {"url":"https://large.test/","time_usec":1e300,"visits_count":2147483648}]}
            """u8.ToArray(), First);
        Assert.Equal(2, visits.Length);
        Assert.Equal(new Visit("OK", "https://example.com/ok", First), visits[0]);
        Assert.Equal(History.MostVisits, visits[1].Count);
        Assert.Equal(9999, visits[1].At.Year);
        Assert.Throws<InvalidDataException>(() => HistoryExport.Parse("""{"history":[]}"""u8.ToArray()));
        Assert.Throws<InvalidDataException>(() =>
            HistoryExport.Parse("""{"metadata":{"data_type":"history"},"history":[1]}"""u8.ToArray()));
    }
}
