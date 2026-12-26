using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FilterResponsesTests
{
    private static readonly Uri Page = new("https://sub.alpha.example/");

    [Fact]
    public void DirectAndConditionalResponsesRequireScopedFirstPartyXHR()
    {
        var direct = FilterRules.Convert("||alpha.example/events/$redirect=noop.json");
        Assert.Equal(1, direct.Count);
        Assert.Equal(0, direct.Skipped);
        var target = new Uri(Page, "/events/data");
        Assert.Equal("{}", direct.Evaluate(target, Page, "xhr").Response?.Body);
        Assert.False(direct.Evaluate(target, Page, "script").Blocked);
        Assert.False(direct.Evaluate(target, new("https://other.example/"), "xhr").Blocked);
        Assert.Null(direct.Evaluate(target, new("https://alpha.example/"), "xhr").Response);
        var conditional = "||alpha.example/events/$xhr,redirect-rule=nooptext";
        var block = "||alpha.example/events/$xmlhttprequest";
        foreach (var rules in new[] { conditional + "\n" + block, block + "\n" + conditional })
        {
            var result = FilterRules.Convert(rules);
            Assert.Equal(1, result.Count);
            Assert.Equal(0, result.Skipped);
            Assert.Equal("text/plain", result.Evaluate(target, Page, "xhr").Response?.Mime);
        }
        foreach (var narrower in new[] { "3p", "image", "match-case", "domain=beta.example" })
            Assert.Null(FilterRules.Convert("||alpha.example/events/$" + narrower + "\n" + conditional).Evaluate(target, Page, "xhr").Response);
        var alone = FilterRules.Convert(conditional);
        Assert.Equal(0, alone.Count);
        Assert.Equal(1, alone.Skipped);
    }

    [Theory]
    [InlineData("||alpha.example/events/$xhr,redirect=https://other.example")]
    [InlineData("||alpha.example/events/$script,redirect=noopjs")]
    [InlineData("||alpha.example/events/$xhr,redirect=noopjson,redirect=nooptext")]
    [InlineData("||alpha.example/a*b*c$xhr,redirect=noopjson")]
    [InlineData("/record*send$xhr,redirect=noopjson,domain=alpha.example")]
    [InlineData("/record$xhr,redirect=noopjson")]
    [InlineData("/record$xhr,redirect=noopjson,domain=alpha.example,third-party")]
    [InlineData("/record$xhr,redirect=noopjson,domain=alpha.example|~beta.example")]
    public void UnsupportedResponsesAreSkipped(string input) => Assert.Equal(1, FilterRules.Convert(input).Skipped);

    [Fact]
    public void LocalMimeTypesCaseWildcardsAndConflicts()
    {
        var rules = FilterRules.Convert("""
            ||alpha.example/api/*/result^$xhr,redirect=noopjson
            ||alpha.example/note|$xhr,redirect=noop.txt,match-case
            ||alpha.example/lib$xhr,redirect=noopjs
            ||alpha.example/style$xhr,redirect=noop.css
            ||alpha.example/frame$xhr,redirect=noopframe
            ||alpha.example/conflict$xhr,redirect=nooptext
            ||alpha.example/conflict$xhr,redirect=noopjson
            @@||alpha.example/api/keep/$xhr
            """);
        Assert.Equal(0, rules.Skipped);
        Assert.Equal("application/json", Mime("/api/v2/result?q=1"));
        Assert.Equal("text/plain", Mime("/note"));
        Assert.Equal("application/javascript", Mime("/lib"));
        Assert.Equal("text/css", Mime("/style"));
        Assert.Equal("text/html", Mime("/frame"));
        foreach (var path in new[] { "/NOTE", "/note2", "/api/a/results", "/api/keep/result", "/conflict" })
            Assert.Null(Mime(path));
        string? Mime(string path) => rules.Evaluate(new(Page, path), Page, "xhr").Response?.Mime;
    }

    [Fact]
    public void ExceptionsCanExcludeOneSiteOrBoth()
    {
        const string pair = "/log$xhr,redirect=noopjson,domain=alpha.example|beta.example\n/log$xhr\n";
        var exceptions = FilterRules.Convert(pair + "@@||alpha.example^$document");
        var beta = new Uri("https://beta.example/");
        Assert.False(exceptions.Evaluate(new(Page, "/log"), Page, "xhr").Blocked);
        Assert.Equal("{}", exceptions.Evaluate(new(beta, "/log"), beta, "xhr").Response?.Body);
        var all = FilterRules.Convert(pair + "@@/^[a-z]+:/$xhr");
        Assert.False(all.Evaluate(new(beta, "/log"), beta, "xhr").Blocked);
        Assert.False(all.Evaluate(new(Page, "/log"), Page, "xhr").Blocked);
    }
}
