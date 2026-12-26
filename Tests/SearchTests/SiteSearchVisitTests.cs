using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SiteSearchVisitTests
{
    [Fact]
    public void TwoShortcutsToOneSiteDoNotDoubleItsVisits()
    {
        var shortcuts = new Dictionary<string, string>
        {
            ["zqz"] = "https://first.example/?q=%s",
            ["zqsecond"] = "https://second.example/?q=%s",
            ["zqthird"] = "https://second.example/other?q=%s"
        };
        var visit = new Visit("Second", "https://second.example/", DateTimeOffset.UtcNow);
        Assert.Equal("first.example", SiteSearch.Match("zq", shortcuts, Enumerable.Repeat(visit, 6))?.Host);
        Assert.Equal("second.example", SiteSearch.Match("zq", shortcuts, Enumerable.Repeat(visit, 10))?.Host);
        Assert.Equal("first.example", SiteSearch.Match("zqz", shortcuts, Enumerable.Repeat(visit, 10))?.Host);
    }

    [Fact]
    public void OneExactNameNeedsNoHistory() =>
        Assert.Equal("google.com", SiteSearch.Match("google", [], HistoryMustNotBeRead())?.Host);

    private static IEnumerable<Visit> HistoryMustNotBeRead()
    {
        yield return new Visit("", "https://google.com/", DateTimeOffset.UtcNow);
        throw new InvalidOperationException("An exact name must not read history.");
    }
}
