using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class KeywordAddressTests
{
    [Fact]
    public void BareSiteShortcutGetsHttpsAndExistingSchemeStaysInPlace()
    {
        const string typed = "www.youtube.com/results?search_query=%s";
        Assert.Equal("https://" + typed, Keyword.Address(typed));
        Assert.Null(Keyword.Problem("yt", typed, []));
        Assert.Equal("http://example.com/?q=%s", Keyword.Address(" http://example.com/?q=%s "));
        Assert.Equal("", Keyword.Address(""));
    }

    [Theory]
    [InlineData("www.youtube.com/results?search_query=")]
    [InlineData("%s.example.com")]
    [InlineData("javascript:alert(%s)")]
    [InlineData("https://example.test/?q=%s&two=%s")]
    [InlineData("https://example.test:%s/")]
    public void UnsafeOrAmbiguousTemplatesAreRefused(string input) =>
        Assert.NotNull(Keyword.Problem("yt", input, []));

    [Fact]
    public void MatchRequiresOneWordAndARealQuery()
    {
        var keywords = new Dictionary<string, string> { ["yt"] = "https://www.youtube.com/results?search_query=%s" };
        Assert.Null(Keyword.Match("yt  ", keywords));
        Assert.Null(Keyword.Match("yt", keywords));
        Assert.Null(Keyword.Match("other cats", keywords));
        Assert.NotNull(Keyword.Problem("Yt", keywords["yt"], keywords));
        Assert.NotNull(Keyword.Problem("two words", keywords["yt"], []));
        Assert.NotNull(Keyword.Problem(" ", keywords["yt"], []));
        Assert.Equal((keywords["yt"], "cats"), Keyword.Match("YT   cats ", keywords));
    }
}
