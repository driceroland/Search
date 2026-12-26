using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SiteSearchTests
{
    [Fact]
    public void KeywordSiteShortcutCanBeOfferedByItsKeyword()
    {
        var shortcuts = new Dictionary<string, string> { ["grk"] = "https://grok.com/?q=%s" };
        var site = SiteSearch.Match("gr", shortcuts);
        Assert.NotNull(site);
        Assert.Equal("Grok", site.Name);
        Assert.Equal("grok.com", site.Host);
        Assert.Equal(shortcuts["grk"], site.Template);
        Assert.Equal(["grk"], site.Aliases);
    }

    [Theory]
    [InlineData("AC%2FDC", "AC/DC")]
    [InlineData("daft%20punk", "daft punk")]
    [InlineData("a/b", null)]
    public void PathSearchDecodesOnlyOneSegment(string path, string? expected)
    {
        var site = SiteSearch.BuiltIn.Single(item => item.Host == "open.spotify.com");
        Assert.Equal(expected, SiteSearch.Words(new Uri("https://open.spotify.com/search/" + path), site.Template));
    }

    [Fact]
    public void GeneratedSitesAndAliasesMatchTheRelease()
    {
        Assert.Equal(16, SiteSearch.BuiltIn.Count);
        Assert.Equal("youtube.com", SiteSearch.Match("yt", [])?.Host);
        Assert.Equal("Google Maps", SiteSearch.Match("google m", [])?.Name);
        Assert.Equal("Figma Community", SiteSearch.Match("figma com", [])?.Name);
        Assert.Null(SiteSearch.Match("red panda", []));
        Assert.Null(SiteSearch.Match("g", []));
        Assert.Null(SiteSearch.Match("git/", []));
        Assert.Null(SiteSearch.Match("bank", [], learned: [new SearchSite("Bank", "example.com", "https://example.com/?q=%s")]));
    }

    [Fact]
    public void QuerySearchHonorsTheSitePortAndPathAndDeduplicatesPastSearches()
    {
        const string template = "https://www.example.org/search?q=%s";
        var site = new SearchSite("Example", "example.org", template);
        Assert.Equal("one two+three", SiteSearch.Words(new Uri("https://example.org/search/?q=one+two%2Bthree"), template));
        Assert.Null(SiteSearch.Words(new Uri("https://example.org:8080/search?q=cat"), template));
        Assert.Null(SiteSearch.Words(new Uri("https://example.org/other?q=cat"), template));
        Assert.Null(SiteSearch.Words(new Uri("https://another.org/search?q=cat"), template));
        Assert.Null(SiteSearch.Words(new Uri("https://example.org/search?q=a%0Ab"), template));
        var visits = new[] { "red+panda", "RED%20panda", "red+fox" }.Select((query, index) =>
            new Visit("Result", "https://example.org/search?q=" + query, DateTimeOffset.UnixEpoch.AddDays(-index)));
        Assert.Equal(["red panda", "red fox"], SiteSearch.Past(site, visits));
    }
}
