using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ClosedWindowsHistoryTests
{
    private static WindowSession Window(string profile = "Default", bool pin = false)
    {
        var page = new Tab { Url = "https://example.org/1" };
        if (pin) page.SetPin(true);
        var first = new Workspace { Profile = profile, Tabs = [page, new Tab { Private = true, Url = "https://secret.test/" }] };
        var second = new Workspace { Profile = profile, Tabs = [new Tab { Url = "https://example.org/2" }] };
        return new WindowSession { SpaceId = first.Id, Spaces = [first, second] };
    }

    [Fact]
    public void EmptyAndPrivateWindowsAreExcluded()
    {
        var archive = new ClosedWindows();
        archive.Remember(new WindowSession(), "Default");
        var window = Window();
        window.PrivateWindow = true;
        archive.Remember(window, "Default");
        Assert.Empty(archive.Entries);
    }

    [Fact]
    public void TakingAnEntryOncePreservesWindowAndPinnedTabAcrossSerialization()
    {
        var archive = new ClosedWindows();
        archive.Remember(Window(pin: true), "Default");
        var json = System.Text.Json.JsonSerializer.Serialize(archive);
        Assert.DoesNotContain("secret", json);
        var restored = System.Text.Json.JsonSerializer.Deserialize<ClosedWindows>(json)!;
        var item = Assert.Single(restored.All("Default"));
        Assert.Equal(2, item.TabCount);
        Assert.Null(restored.Take(item.Id, "Other"));
        var session = restored.Take(item.Id, "Default")!;
        var browser = new Browser(session, new());
        browser.Restore();
        var page = Assert.Single(browser.Space.Tabs);
        Assert.True(page.Pinned);
        Assert.Equal(page.Url, page.PinHome);
        Assert.Null(restored.Take(item.Id, "Default"));
        Assert.Empty(restored.All("Default"));
    }

    [Fact]
    public void ProfileAndWindowTimesLimitClearing()
    {
        var archive = new ClosedWindows();
        var now = DateTimeOffset.UtcNow;
        archive.Remember(Window(), "Default", now.AddDays(-1));
        archive.Remember(Window("Other"), "Other", now);
        archive.Remember(Window(), "Default", now);
        Assert.Equal([now, now.AddDays(-1)], archive.All("Default").Select(entry => entry.At));
        archive.Forget("Default", now.AddHours(-2));
        Assert.Equal(now.AddDays(-1), Assert.Single(archive.All("Default")).At);
        archive.Forget("Default", DateTimeOffset.MinValue);
        Assert.Equal("Other", Assert.Single(archive.Entries).Profile);
        Assert.True(archive.PurgeBackup);
        for (var n = 0; n < 28; n++) archive.Remember(Window(), "Default");
        Assert.Equal(25, archive.Entries.Count);
        Assert.Empty(archive.All("Other"));
    }

    [Fact]
    public void PurgingTheRecoveryCopyKeepsForgottenWindowsOutAfterReload()
    {
        using var scratch = new TemporaryStore();
        var archive = new ClosedWindows();
        var now = DateTimeOffset.UtcNow;
        archive.Remember(Window(), "Default", now.AddDays(-2));
        archive.Remember(Window(), "Default", now);
        archive.Remember(Window("Other"), "Other", now);
        var after = archive.All("Default").First().Id;
        scratch.Store.Write("closed-windows", archive);
        scratch.Store.Write("closed-windows", archive);

        archive.Forget("Default", now);
        scratch.Store.Write("closed-windows", archive, keepBackup: !archive.PurgeBackup);
        var restored = scratch.Store.Read("closed-windows", () => new ClosedWindows());
        Assert.Null(restored.Take(after, "Default"));
        Assert.Equal(now.AddDays(-2), Assert.Single(restored.All("Default")).At);
        Assert.Single(restored.All("Other"));
        Assert.False(File.Exists(Path.Combine(scratch.Store.DirectoryPath, "closed-windows.json.bak")));
    }

    private sealed class TemporaryStore : IDisposable
    {
        public Store Store { get; } = new(Directory.CreateTempSubdirectory("Search-closed-windows-").FullName);
        public void Dispose() => Directory.Delete(Store.DirectoryPath, recursive: true);
    }
}
