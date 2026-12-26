using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FilterRulesTests
{
    private static readonly Uri Page = new("https://news.site.test/");

    [Fact]
    public void DomainAnchorsOnlyMatchHostsIncludingWithCredentialsAndPorts()
    {
        var rules = FilterRules.Convert("||ads.example.com^");
        foreach (var target in new[] { "https://ads.example.com/x", "https://sub.ads.example.com/",
            "http://ads.example.com:8443/x", "wss://ads.example.com/socket", "https://a.b@ads.example.com/",
            "https://user:pw@sub.ads.example.com:8443/x" })
            Assert.True(rules.Evaluate(new(target), Page, "script").Blocked, target);
        foreach (var target in new[] { "https://notads.example.com/", "https://ads.example.com.evil.test/",
            "https://example.com/ads.example.com/x", "https://ads.example.com@evil.test/", "https://evil.test/?u=.ads.example.com/" })
            Assert.False(rules.Evaluate(new(target), Page, "script").Blocked, target);
        var allowed = FilterRules.Convert("@@||good.example.com^\ntrack");
        Assert.True(allowed.Evaluate(new("https://good.example.com:123@tracker.test/"), Page, "script").Blocked);
        Assert.False(allowed.Evaluate(new("https://user@sub.good.example.com/track"), Page, "script").Blocked);
    }

    [Fact]
    public void ResourceTypesPartiesAndCaseMatchBeforeExceptions()
    {
        var rules = FilterRules.Convert("""
            @@||ads.example.com/Pixel.js?allowed$script
            ||ads.example.com/Pixel.js$third-party,script,match-case
            other$1p,xhr,important
            """);
        Assert.Equal(0, rules.Skipped);
        var target = new Uri("https://sub.ads.example.com/Pixel.js");
        Assert.True(rules.Evaluate(target, Page, "script").Blocked);
        Assert.False(rules.Evaluate(target, Page, "image").Blocked);
        Assert.False(rules.Evaluate(target, new("https://example.com/"), "script").Blocked);
        Assert.False(rules.Evaluate(new(target, "/pixel.js"), Page, "script").Blocked);
        Assert.False(rules.Evaluate(new(target, "?allowed"), Page, "script").Blocked);
        Assert.True(rules.Evaluate(new(Page, "/other"), Page, "xhr").Blocked);
        Assert.False(rules.Evaluate(new(target, "/other"), Page, "xhr").Blocked);
    }

    [Fact]
    public void NetworkDomainOptionsAndCosmetics()
    {
        var rules = FilterRules.Convert("""
            resource$domain=example.com|news.test
            another$domain=~example.com
            ##.generic
            ##.also-generic
            a.com,b.com##.site
            ~a.com##.outside
            """);
        Assert.Equal(5, rules.Count);
        Assert.Equal(0, rules.Skipped);
        Assert.Equal([".generic", ".also-generic", ".site"], rules.Selectors(new("https://a.com/")));
        Assert.Equal([".generic", ".also-generic", ".outside"], rules.Selectors(Page));
        var site = new Uri("https://www.example.com/");
        Assert.True(rules.Evaluate(new(Page, "resource"), site, "other").Blocked);
        Assert.False(rules.Evaluate(new(Page, "another"), site, "other").Blocked);
        Assert.True(rules.Evaluate(new(Page, "another"), Page, "other").Blocked);
    }

    [Theory]
    [InlineData("elemhide", 0, true)]
    [InlineData("generichide", 1, true)]
    [InlineData("document", 0, false)]
    public void PageExceptionsHaveIndependentScopes(string option, int count, bool blocked)
    {
        var rules = FilterRules.Convert("@@||site.test^$" + option + "\nsite.test##.site\n##.generic\nads.js");
        var selectors = rules.Selectors(Page);
        Assert.Equal(count, selectors.Count);
        if (count > 0) Assert.Equal(".site", selectors[0]);
        Assert.Equal(blocked, rules.Evaluate(new(Page, "/ads.js"), Page, "script").Blocked);
    }

    [Fact]
    public void AnchorsSeparatorsWildcardsAndSafeRegex()
    {
        var rules = FilterRules.Convert("|https://example.com/ads^*pixel.js|\n/asset[0-9]+\\.png$/");
        Assert.Equal(0, rules.Skipped);
        Assert.True(Matches("ads/a/pixel.js"));
        Assert.False(Matches("adstuff/pixel.js"));
        Assert.False(Matches("ads/a/pixel.js?x"));
        Assert.True(Matches("asset20.png"));
        bool Matches(string path) => rules.Evaluate(new("https://example.com/" + path), Page, "image").Blocked;
    }

    [Fact]
    public void UnsupportedRulesAndCommentsAreNeverRun()
    {
        var result = FilterRules.Convert("""
            [Adblock Plus 2.0]
            ! A comment
            supported
            a.com##+js(something)
            a.com#?#.procedural
            a.com##p:has-text(Example)
            a.com##^script
            a.com#@#.slot
            thing$redirect=noop
            thing$csp=none
            thing$removeparam=x
            thing$header=x
            thing$domain=a.com|~b.com
            /x|y/
            /x{4}/
            /\d+/
            /\btrack/
            café
            ##@import url('https://bad.invalid')
            ##.box{background:url('https://bad.invalid')}
            """);
        Assert.Equal(1, result.Count);
        Assert.Equal(17, result.Skipped);
    }

    [Fact]
    public void EightListLimitReservesExceptionsRegardlessOfInputOrder()
    {
        var blocks = string.Concat(Enumerable.Repeat("pixel.js\n", 10));
        var exceptions = string.Concat(Enumerable.Repeat("@@allowed.js\n", 149_999));
        var result = FilterRules.Compile([blocks, exceptions]);
        Assert.Equal(150_007, result.Count);
        Assert.Equal(2, result.Skipped);
        Assert.False(result.Evaluate(new(Page, "pixel.js?allowed.js"), Page, "script").Blocked);
    }

    [Theory]
    [InlineData(" HTTPS://www.Example.com./path ", "example.com")]
    [InlineData("*.news.example.com", "news.example.com")]
    [InlineData("localhost:9000", "localhost")]
    [InlineData("www.local", "www.local")]
    [InlineData("no host", null)]
    public void PausedSitesUseTheReleaseHostFormat(string input, string? expected)
    {
        Assert.Equal(expected, Shield.NormalizedHost(input));
        Assert.True(Shield.Paused(["example.com"], "news.example.com."));
        Assert.False(Shield.Paused(["example.com"], "notexample.com"));
        Assert.False(Shield.Paused(["com"], "example.com"));
        Assert.True(Shield.Paused(["localhost"], "localhost"));
    }
}
