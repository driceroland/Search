using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ArchiveTests
{
    [Fact]
    public void RepeatingAPageMovesItsSanitizedAddressToTheTopAndNeverRecordsPrivatePages()
    {
        var now = DateTimeOffset.UtcNow;
        var library = new Library();
        library.ArchiveTab(new Tab { Url = "https://alice:secret@example.test/a", Title = "Old" }, now.AddHours(-2));
        library.ArchiveTab(new Tab { Url = "https://example.test/b" }, now.AddHours(-1));
        library.ArchiveTab(new Tab { Url = "https://example.test/a", Title = "New" }, now);
        library.ArchiveTab(new Tab { Url = "https://example.test/c", Private = true }, now);
        library.ArchiveTab(new Tab { Url = Address.Settings }, now);
        Assert.Equal(2, library.ArchivedTabs.Count);
        Assert.Equal("New", library.ArchivedTabs[0].Title);
        Assert.Equal("https://example.test/a", library.ArchivedTabs[0].Url);
        Assert.DoesNotContain("secret", JsonSerializer.Serialize(library));
    }

    [Fact]
    public void LoadingSortsTrimsAndLimitsTheList()
    {
        var now = DateTimeOffset.UtcNow;
        var rows = Enumerable.Range(0, 605).Select(index =>
            new Archived(Guid.NewGuid(), $"https://example.test/{index}", "Item", now.AddMinutes(-index))).Reverse();
        var result = Archive.Trimmed(rows, now);
        Assert.Equal(500, result.Count);
        Assert.Equal(now, result[0].Closed);
        Assert.Equal(now.AddMinutes(-499), result[^1].Closed);
        Assert.Single(Archive.Trimmed([result[0] with { Closed = now.AddDays(-30) },
            result[1] with { Closed = now.AddDays(-30).AddSeconds(-1) }], now));
    }

    [Fact]
    public void SearchSpansTitleAndUrlAndExpiredEntriesDisappearWithoutAnEdit()
    {
        var now = DateTimeOffset.UtcNow;
        var library = new Library();
        library.ArchiveTab(new Tab { Url = "https://book.example.test/part-one", Title = "Spring Garden" }, now.AddDays(-29));
        library.ArchiveTab(new Tab { Url = "https://book.example.test/two", Title = "Reading" }, now);
        Assert.Equal("Spring Garden", Assert.Single(Archive.Listed(library.ArchivedTabs, "PART-one  garden", now)).Title);
        Assert.Empty(Archive.Listed(library.ArchivedTabs, "garden two", now));
        Assert.Single(Archive.Listed(library.ArchivedTabs, "", now.AddDays(2)));
    }

    [Fact]
    public void ArchivedPagesSurviveRelaunchAndFollowThisProfilesHistoryCutoff()
    {
        var now = DateTimeOffset.UtcNow;
        var a = new Library();
        var b = new Library();
        a.ArchiveTab(new Tab { Url = "https://example.test/older" }, now.AddDays(-1));
        a.ArchiveTab(new Tab { Url = "https://example.test/recent" }, now);
        var restored = JsonSerializer.Deserialize<Library>(JsonSerializer.Serialize(a))!;
        Assert.Empty(b.ArchivedTabs);
        Assert.Equal(2, restored.ArchivedTabs.Count);
        restored.ForgetHistorySince(now);
        Assert.Equal("https://example.test/older", Assert.Single(restored.ArchivedTabs).Url);
        restored.ForgetHistorySince(null);
        Assert.Empty(restored.ArchivedTabs);
        Assert.Equal(2, a.ArchivedTabs.Count);
    }
}
