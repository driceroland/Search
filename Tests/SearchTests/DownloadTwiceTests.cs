using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DownloadTwiceTests
{
    private const string Url = "https://files.example/report.pdf?v=1";
    private const string FilePath = @"W:\Downloads\report.pdf";

    [Fact]
    public void TheSameTransferStillComingInTakesPriority()
    {
        var active = Record(Url) with { Status = "Downloading" };
        Assert.Same(active, Loot.Duplicate(Url, [active], [Record(Url)], _ => true));
    }

    [Fact]
    public void CompletedDownloadMustStillBeAtItsDestination()
    {
        var kept = Record(Url);
        Assert.Same(kept, Loot.Duplicate(Url, [], [kept], path => path == FilePath));
        Assert.Null(Loot.Duplicate(Url, [], [kept], _ => false));
    }

    [Theory]
    [InlineData("https://files.example/report.pdf?v=2", Url)]
    [InlineData("https://files.example/other.pdf?v=1", Url)]
    [InlineData("blob:https://files.example/1234", "blob:https://files.example/1234")]
    [InlineData("data:text/plain,hi", "data:text/plain,hi")]
    [InlineData(Url, "")]
    public void DifferentOpaqueAndForgottenAddressesAreNeverDuplicates(string asked, string kept)
    {
        Assert.Null(Loot.Duplicate(asked, [Record(kept)], [Record(kept)], _ => true));
    }

    [Fact]
    public void CredentialsAreDiscardedForMatchingAndSaving()
    {
        const string signed = "https://me:password@files.example/report.pdf?v=1";
        var kept = Record(Url);
        Assert.Same(kept, Loot.Duplicate(signed, [], [kept], _ => true));
        var entries = new List<Download>();
        Loot.Add(entries, Record(signed));
        Assert.Equal(Url, Assert.Single(entries).Url);
    }

    [Fact]
    public void ClearingHistoryRemovesAddressesAndPreservesSavedFiles()
    {
        var cutoff = DateTimeOffset.UtcNow;
        var entries = new List<Download> { Record(Url) with { At = cutoff.AddMinutes(-1) },
            Record(Url) with { Path = @"W:\Downloads\new-report.pdf", At = cutoff } };
        Loot.ForgetAddresses(entries, cutoff);
        Assert.Equal(Url, entries[0].Url);
        Assert.Equal("", entries[1].Url);
        Loot.ForgetAddresses(entries);
        Assert.Equal(FilePath, entries[0].Path);
        Assert.All(entries, item => Assert.Equal("", item.Url));
    }

    [Fact]
    public void RecordListIsBoundedAndUpdatingAPathMovesTheEntryToTheFront()
    {
        var entries = new List<Download>();
        for (var index = 0; index < 60; index++)
            Loot.Add(entries, Record(Url) with { Path = @"W:\Downloads\" + index + ".pdf" });
        Assert.Equal(50, entries.Count);
        Loot.Add(entries, entries[^1] with { Name = "Renamed" });
        Assert.Equal(50, entries.Count);
        Assert.Equal("Renamed", entries[0].Name);
        Assert.Equal(50, entries.Select(entry => entry.Path).Distinct().Count());
    }

    [Fact]
    public void APrivacyRewriteCannotRestoreTheOldDownloadAddressFromABackup()
    {
        var dir = Path.Combine(Path.GetTempPath(), "search-loot-" + Guid.NewGuid().ToString("N"));
        var store = new Store(dir);
        var library = new Library { Downloads = [Record(Url)] };
        try
        {
            store.Write("library", library);
            store.Write("library", library);
            var backup = Path.Combine(dir, "library.json.bak");
            Assert.True(File.Exists(backup));
            Loot.ForgetAddresses(library.Downloads);
            store.Write("library", library, keepBackup: false);
            Assert.False(File.Exists(backup));
            Assert.Equal("", Assert.Single(store.Read("library", () => new Library()).Downloads).Url);
        }
        finally
        {
            File.Delete(Path.Combine(dir, "library.json"));
            File.Delete(Path.Combine(dir, "library.json.bak"));
            Directory.Delete(dir);
        }
    }

    [Fact]
    public void RepeatWarningDefaultsToOn() => Assert.True(new Preferences().WarnDownloadingTwice);

    private static Download Record(string address) => new("report.pdf", address, FilePath, "Completed");
}
