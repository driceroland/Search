using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class CustomFiltersTests
{
    private static readonly Uri Source = new("https://news.example/");

    [Fact]
    public void ListUrlsRequireHttpsAndDeduplicateAfterNormalization()
    {
        Assert.Equal("https://example.com/a?b=1", CustomFilters.SubscriptionUrl(" HTTPS://EXAMPLE.COM:443/a?b=1#part ")?.AbsoluteUri);
        foreach (var bad in new[] { "http://example.com/", "file:///filters", "https:///file", "https://@example.com/",
            "https://name:pass@example.com/", "example.com" })
            Assert.Null(CustomFilters.SubscriptionUrl(bad));
        Assert.Equal(["https://example.com/Two"], CustomFilters.NewSubscriptions(
            ["https://EXAMPLE.com/one#part", "https://example.com/Two", "https://example.com:443/Two"], ["https://example.com/one"]));
    }

    [Fact]
    public async Task CachedRulesSurviveFailedRefreshAndOnlyUpdateWhenEnabled()
    {
        using var root = new Fixture();
        var prefs = new Preferences { FilterSubscriptions = ["https://example.com/list"] };
        var hits = 0;
        using var service = new FilterService(root.Path, (_, _) =>
            ++hits == 1 ? Task.FromResult("subscription-pixel.js") : throw new HttpRequestException("Offline"));
        await service.Update(prefs, force: true);
        Assert.Equal(0, hits);
        prefs.UsesCustomFilters = true;
        await service.Update(prefs);
        await service.Update(prefs, scheduled: true);
        Assert.Equal(1, hits);
        await service.Update(prefs, force: true);
        Assert.Equal(2, hits);
        Assert.Equal("Offline", Assert.Single(service.Errors).Value);
        Assert.True(service.Rules.Evaluate(new(Source, "subscription-pixel.js"), Source, "script").Blocked);
        using var offline = new FilterService(root.Path, (_, _) => throw new InvalidOperationException("Unexpected network access"));
        await offline.Update(prefs, cacheOnly: true);
        await offline.Update(prefs, scheduled: true);
        Assert.True(offline.Rules.Evaluate(new(Source, "subscription-pixel.js"), Source, "script").Blocked);
        prefs.FilterSubscriptions.Clear();
        await offline.Update(prefs);
        Assert.Equal(0, offline.Rules.Count);
        Assert.Empty(Directory.GetFiles(root.Path, "*.txt", SearchOption.AllDirectories));
    }

    [Fact]
    public async Task UpdatePublishesCompleteListsAndRejectsBrokenDownloads()
    {
        using var root = new Fixture();
        var prefs = new Preferences { UsesCustomFilters = true, CustomFilters = "mine.js",
            FilterSubscriptions = ["https://example.com/one", "https://example.com/two"] };
        var broken = false;
        using var service = new FilterService(root.Path, (url, _) => Task.FromResult(broken ? "<html>Error</html>" : url.AbsolutePath));
        List<int> counts = [];
        service.Changed += () => counts.Add(service.Rules.Count);
        await service.Update(prefs, force: true);
        Assert.DoesNotContain(2, counts);
        Assert.Equal(3, service.Rules.Count);
        broken = true;
        await service.Update(prefs, force: true);
        Assert.Equal(2, service.Errors.Count);
        Assert.Equal(3, service.Rules.Count);
        prefs.CustomFilters = "new.js";
        await service.Update(prefs);
        Assert.False(service.Rules.Evaluate(new(Source, "mine.js"), Source, "script").Blocked);
        Assert.True(service.Rules.Evaluate(new(Source, "one"), Source, "script").Blocked);
    }

    [Fact]
    public async Task DisablingDuringDownloadCannotReinstallOldRules()
    {
        using var root = new Fixture();
        var prefs = new Preferences { UsesCustomFilters = true, FilterSubscriptions = ["https://example.com/list"] };
        var start = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var finish = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        using var service = new FilterService(root.Path, (_, _) => { start.SetResult(); return finish.Task; });
        var pending = service.Update(prefs);
        await start.Task.WaitAsync(TimeSpan.FromSeconds(5));
        prefs.UsesCustomFilters = false;
        await service.Update(prefs);
        finish.SetResult("old.js");
        await pending;
        Assert.False(service.Busy);
        Assert.Equal(0, service.Rules.Count);
        Assert.Empty(Directory.GetFiles(root.Path, "*.txt", SearchOption.AllDirectories));
    }

    private sealed class Fixture : IDisposable
    {
        public string Path { get; } = Directory.CreateTempSubdirectory("Search-Filters-").FullName;
        public void Dispose() => Directory.Delete(Path, true);
    }
}
