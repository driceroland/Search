using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HistoryCapTests
{
    [Fact]
    public void FrequentAndRecentPagesSurvivePruningWhileDiskUsesTheScore()
    {
        var library = new Library();
        var now = DateTimeOffset.UtcNow;
        for (var index = 0; index < 10; index++)
            for (var repeat = 0; repeat < 5; repeat++)
                library.Record(new Tab { Title = "Favourite", Url = $"https://site{index}.example/" }, now.AddHours(-1));
        for (var index = 10; index < History.Cap + History.Slack + 610; index++)
            library.Record(new Tab { Title = "Once", Url = $"https://site{index}.example/" }, now.AddTicks(index));
        Assert.InRange(library.History.Count, History.Cap, History.Cap + History.Slack);
        Assert.Equal(History.Cap, library.SavedHistory.Count);
        Assert.Equal(10, library.SavedHistory.Count(item => item.Title == "Favourite"));
        Assert.Equal("https://site3.example/", library.Offers("site3.example").First().Url);
    }

    [Fact]
    public void TheNewestPageSurvivesTheCutEvenWhenOlderOnesAreMorePopular()
    {
        var library = new Library();
        var now = DateTimeOffset.UtcNow;
        library.ImportHistory(Enumerable.Range(0, History.Cap + History.Slack)
            .Select(index => new Visit("Old", $"https://site{index}.example/", now.AddDays(-1), 3)));
        Assert.Equal(History.Cap + History.Slack, library.History.Count);
        library.Record(new Tab { Title = "Fresh", Url = "https://fresh.example/" }, now);
        Assert.Equal(History.Cap, library.History.Count);
        Assert.Equal("Fresh", History.Recent(library.History, [], false).First().Title);
        Assert.Equal("Fresh", History.Everything(library.History).First().Title);
        Assert.Equal("Fresh", library.Offers("fresh.exa").First().Label);
    }

    [Fact]
    public void CountsDecayAndUnusedPrefixCreditsDisappear()
    {
        var library = new Library();
        var now = DateTimeOffset.UtcNow;
        library.ImportHistory([
            new Visit("Busy", "https://busy.example/", now.AddDays(-7), 20),
            new Visit("Busyish", "https://busyish.example/", now, 2),
            new Visit("Former", "https://busyformer.example/", now.AddDays(-365), 500)
        ]);
        Assert.Equal(["Busy", "Busyish", "Former"], library.Offers("busy").Select(item => item.Label));
        library.ForgetHistory(library.History.Select(item => item.Key));
        Assert.Empty(library.Offers("busy"));
    }

    [Fact]
    public void MultipleShortcutsShareVisitTotalsIncludingSubdomainsAndPathBoundaries()
    {
        Visit[] history = [
            new("Base", "https://www.atlas.example/maps", DateTimeOffset.UtcNow, 2),
            new("Route", "https://atlas.example/maps/routes", DateTimeOffset.UtcNow, 6),
            new("Not a map", "https://atlas.example/mapspro", DateTimeOffset.UtcNow, 7),
            new("Subdomain", "https://mail.atlas.example/maps", DateTimeOffset.UtcNow, 10)
        ];
        var counts = History.Visits(history, ["atlas.example", "atlas.example/maps", "atlas.example", "other.example"]);
        Assert.Equal(25, counts["atlas.example"]);
        Assert.Equal(8, counts["atlas.example/maps"]);
        Assert.Equal(0, counts["other.example"]);
        var shortcuts = new Dictionary<string, string>
        {
            ["zqz"] = "https://first.example/?q=%s", ["zqsecond"] = "https://atlas.example/?q=%s",
            ["zqthird"] = "https://atlas.example/other?q=%s"
        };
        Assert.Equal("atlas.example", SiteSearch.Match("zq", shortcuts, history)?.Host);
        Assert.Equal("first.example", SiteSearch.Match("zqz", shortcuts, history)?.Host);
    }

    [Fact]
    public void SuggestionScoringCombinesWordsPrefixPopularityTyposAndTitleChanges()
    {
        var library = new Library();
        var now = DateTimeOffset.UtcNow;
        library.ImportHistory([
            new Visit("team / api", "https://git.example/team/api", now, 5),
            new Visit("Fix api", "https://git.example/team/api/-/merge_requests/1", now, 40),
            new Visit("Pipeline · api", "https://git.example/team/api/-/pipelines/2", now, 20),
            new Visit("Old api", "https://git.example/team/api-old/-/merge_requests/9", now),
            new Visit("Rapid", "https://rapid.example/", now, 5),
            new Visit("Swift · Daily", "https://news.example/guide/concurrency", now)
        ]);
        var offers = library.Offers("api").ToArray();
        Assert.Equal("team / api", offers[0].Label);
        Assert.Equal("Fix api", offers[1].Label);
        Assert.Contains(library.Offers("guide swift"), item => item.Label == "Swift · Daily");
        Assert.Contains(library.Offers("concurency"), item => item.Label == "Swift · Daily");
        Assert.DoesNotContain(library.Offers("da"), item => item.Label == "Swift · Daily");
        Assert.Contains(library.Offers("dai"), item => item.Label == "Swift · Daily");
        library.Retitle("https://news.example/guide/concurrency", "Async");
        Assert.DoesNotContain(library.Offers("daily"), item => item.Url.Contains("news.example"));
        Assert.Contains(library.Offers("async"), item => item.Label == "Async");
        Assert.Contains(library.Offers("githb"), item => item.Url == "https://github.com/");
    }
}
