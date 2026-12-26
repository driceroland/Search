using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class EngineSuggestTests
{
    [Fact]
    public void OpenSearchAnswersAreTrimmedDeduplicatedAndCappedAtSix()
    {
        Assert.Equal(["coffee shop", "coffee pot"],
            Parse("""["coffee",["coffee shop","Coffee","coffee pot"],[],{"extra":true}]""", "coffee"));
        Assert.Equal(["café del mar", "café au lait"],
            Parse("""["café",["café","café del mar"," café au lait ","café del mar"]]""", "Café "));
        Assert.Equal(6, Parse("""["a",["a1","a2","a3","a4","a5","a6","a7"]]""", "a").Count);
        foreach (var junk in new[] { "", "null", "{}", """["x"]""", """["x","y"]""", """["x",[1,2,{}]]""",
            """["x",["","  ","line\nbreak"]]""", "<html>nope</html>", "[\"x\",[\"" + new string('x', 300) + "\"]]" })
            Assert.Empty(Parse(junk, "x"));

        static IReadOnlyList<string> Parse(string answer, string asked) =>
            EngineSuggest.Parse(System.Text.Encoding.UTF8.GetBytes(answer), asked);
    }

    [Fact]
    public void EachReleaseEngineHasAnHttpsEndpointAndEscapesTheQuery()
    {
        Assert.Equal(8, SearchEngine.BuiltIn.Length);
        Assert.Equal("Qwant", SearchEngine.BuiltIn.Last().Name);
        var prefs = new Preferences { SearchSuggestions = true };
        foreach (var engine in SearchEngine.BuiltIn)
        {
            prefs.Engine = engine;
            var url = EngineSuggest.Question("coffee shop", prefs, false, []);
            Assert.NotNull(url);
            Assert.Equal("https", url.Scheme);
            Assert.Contains("coffee%20shop", url.AbsoluteUri);
            Assert.Contains("a%2Bb%20%26%20c", engine.Search("a+b & c").AbsoluteUri);
        }
        var custom = SearchEngine.Custom("www.example.com/search?q={searchTerms}");
        Assert.NotNull(custom);
        Assert.Equal("example.com", custom.Name);
        Assert.Equal("https://www.example.com/search?q=abc", custom.Search("abc").AbsoluteUri);
        Assert.Null(SearchEngine.Custom("https://%s.example.com/"));
        Assert.Null(SearchEngine.Custom("https://example.com/"));
        Assert.Null(SearchEngine.Custom("file:///notes/%s"));
    }

    [Fact]
    public void CustomEndpointUsesHttpsExceptForExplicitLocalFixtures()
    {
        var prefs = new Preferences { SearchSuggestions = true };
        var custom = new SearchEngine("Example", "https://example.org/?q=%s");
        foreach (var value in new[] { "", "http://example.com/?q=%s", "ftp://127.0.0.1/s?q=%s", "file:///tmp/%s", "https://x.example/" })
        {
            prefs.Engine = custom with { Suggestions = value };
            Assert.Null(EngineSuggest.Question("a", prefs, false, [], testing: true));
        }
        foreach (var host in new[] { "localhost", "127.0.0.1" })
        {
            prefs.Engine = custom with { Suggestions = $"http://{host}:9/s?q=%s" };
            Assert.Null(EngineSuggest.Question("a", prefs, false, []));
            Assert.Equal(host, EngineSuggest.Question("a", prefs, false, [], testing: true)?.Host);
        }
        prefs.Engine = custom with { Suggestions = "suggest.example/?q={searchTerms}" };
        Assert.Equal("https://suggest.example/?q=abc", EngineSuggest.Question("abc", prefs, false, [])?.AbsoluteUri);
    }

    [Fact]
    public void PlainWordsAreEligible()
    {
        foreach (var input in new[] { "coffee", "coffee shop near me", "café crème", "iphone 15 pro", "how to tie a tie",
            "what is node.js", "c++ tutorial", "東京 天気", "re: meeting notes", "10:30 train" })
            Assert.True(EngineSuggest.Sendable(input), input);
    }

    [Fact]
    public void AddressesPathsSensitiveInputAndEmptyQueriesStayLocal()
    {
        foreach (var input in new[] { "", " ", "\n", "\t ", "https://example.com", "http://x", "example.com", "www.apple.com/mac",
            "localhost", "localhost:3000", "127.0.0.1", "192.168.1.1:8080", "[::1]:3000", "mailto:me@x.com",
            "javascript:alert(1)", "about:blank", "data:text/html,x", "file:///etc/hosts", "node.js", "a/b", "foo.bar",
            "ftp://files", "chrome-extension://abc", "/Users/person/Documents/taxes.pdf", "~/Desktop", "./build.sh",
            "../secret", @"D:\Users\x", "src/main.swift", "hunter2hunter2x", "any-hypothetical-credential-34",
            new string('a', 24), "4111111111111111", "4111-1111-1111-1111", "my password is Tr0ub4dor&3xyzzy",
            "drice@officecommun.com", "write to me@example.org", "line one\nline two", string.Concat(Enumerable.Repeat("word ", 17)) })
            Assert.False(EngineSuggest.Sendable(input), input);
    }

    [Fact]
    public void OnlyTheConfiguredEngineReceivesWordsOutsidePrivateTabs()
    {
        var prefs = new Preferences();
        var keywords = new Dictionary<string, string> { ["yt"] = "https://www.youtube.com/results?search_query=%s" };
        var google = SiteSearch.Match("google", keywords);
        var reddit = SiteSearch.Match("reddit", keywords);
        Assert.Null(EngineSuggest.Question("coffee", prefs, false, keywords));
        prefs.SearchSuggestions = true;
        Assert.Null(EngineSuggest.Question("coffee", prefs, true, keywords));
        Assert.Null(EngineSuggest.Question("yt cats", prefs, false, keywords));
        Assert.NotNull(EngineSuggest.Question("yt cats", prefs, false, keywords, google));
        Assert.Equal("suggestqueries.google.com", EngineSuggest.Question("coffee", prefs, false, keywords, google)?.Host);
        Assert.Null(EngineSuggest.Question("coffee", prefs, false, keywords, reddit));
        prefs.Engine = SearchEngine.BuiltIn[1];
        Assert.Null(EngineSuggest.Question("coffee", prefs, false, keywords, google));
        Assert.Equal("duckduckgo.com", EngineSuggest.Question("coffee", prefs, false, keywords)?.Host);
        Assert.Null(EngineSuggest.Question("example.com", prefs, false, keywords));
    }
}
