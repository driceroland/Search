using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ReaderTwinTests
{
    private static readonly Uri Page = new("https://www.example.test/guide?q=one#heading");

    [Fact]
    public void ReaderFollowsAppearanceAndOnlyAsksForMarkdownWhenEnabled()
    {
        var prefs = new Preferences();
        Assert.True(prefs.ReaderFollowsLook);
        Assert.Equal(Look.System, prefs.ArticleLook);
        Assert.False(prefs.ReadsTwins);
        Assert.Empty(Reader.Requests(Page, prefs.ReadsTwins, ["/named.md"]));
        prefs.ReaderLook = Look.Dark;
        prefs.ReadsTwins = true;
        prefs.ReaderFontSize = 23;
        var copy = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.Equal(Look.Dark, copy.ArticleLook);
        Assert.Equal(23, copy.ReaderFontSize);
        Assert.True(copy.ReadsTwins);
        copy.ReaderFollowsLook = false;
        Assert.Equal(Look.Light, copy.ArticleLook);
        copy.ReaderFollowsLook = true;
        Assert.Equal(Look.Dark, copy.ArticleLook);
        Assert.Equal(12, Reader.TextSize(-1));
        Assert.Equal(32, Reader.TextSize(99));
        Assert.Equal(18, Reader.TextSize(double.NaN));
    }

    [Fact]
    public void FirstNamedSameOriginCopyTakesPriorityAndGuessRetainsQuery()
    {
        var requests = Reader.Requests(Page, true, ["//other.example/test.md", "/notes/named.md#fragment", "/ignored.md"]).ToArray();
        Assert.Equal(2, requests.Length);
        Assert.Equal("https://www.example.test/notes/named.md", requests[0].Address.AbsoluteUri);
        Assert.True(requests[0].Named);
        Assert.Equal(5000, requests[0].Timeout);
        Assert.Equal("https://www.example.test/guide.md?q=one", requests[1].Address.AbsoluteUri);
        Assert.False(requests[1].Named);
        Assert.Equal(1500, requests[1].Timeout);
        Assert.Equal("example.test · markdown", Reader.Credit(Page));
    }

    [Fact]
    public void FolderUsesIndexAndMarkdownNeverGetsAnotherSuffix()
    {
        var folder = new Uri("http://example.test:8090/a%20b/folder/");
        var request = Assert.Single(Reader.Requests(folder, true, []));
        Assert.Equal("http://example.test:8090/a%20b/folder/index.html.md", request.Address.AbsoluteUri);
        Assert.Empty(Reader.Requests(new Uri(Page, "README.MARKDOWN"), true, []));
        Assert.Single(Reader.Requests(Page, true, ["/guide.md?q=one"]));
        Assert.True(Reader.IsOwnCopy(new Uri(Page, "README.md"), "text/plain; charset=UTF-8"));
        Assert.True(Reader.IsOwnCopy(Page, "text/x-markdown"));
        Assert.False(Reader.IsOwnCopy(Page, "text/plain"));
    }

    [Theory]
    [InlineData("https://www.example.test:8080/a.md")]
    [InlineData("https://www.example.test.other.test/a.md")]
    [InlineData("http://www.example.test/a.md")]
    [InlineData("https://other.example.test/a.md")]
    [InlineData("https://name@www.example.test/a.md")]
    [InlineData("file:///C:/test.md")]
    [InlineData("data:text/markdown,hello")]
    public void NeitherANamedCopyNorItsResponseCanLeaveTheOrigin(string other)
    {
        var foreign = new Uri(other);
        var request = Assert.Single(Reader.Requests(Page, true, [other]));
        Assert.False(request.Named);
        Assert.False(Reader.SameOrigin(Page, foreign));
        Assert.Null(Reader.Twin(Page, request, foreign, "text/markdown", "Do not show this."));
        Assert.Empty(Reader.Requests(new Uri("https://account@www.example.test/"), true, [other]));
    }

    [Theory]
    [InlineData("text/markdown; charset=UTF-8", false, true)]
    [InlineData("TEXT/X-MARKDOWN", false, true)]
    [InlineData("text/plain", true, true)]
    [InlineData("text/plain", false, false)]
    [InlineData("text/html", true, false)]
    [InlineData("application/json", true, false)]
    public void AGuessedAddressMustDeclareMarkdown(string type, bool named, bool accepted) =>
        Assert.Equal(accepted, Reader.Accepts(type, named));

    [Fact]
    public void CopyIsBoundedAndCannotBeAnHtmlFallback()
    {
        Assert.False(Reader.IsMarkdownText(null));
        Assert.False(Reader.IsMarkdownText(" \n<html lang='en'>"));
        Assert.False(Reader.IsMarkdownText("\t<!DOCTYPE HTML>"));
        Assert.False(Reader.IsMarkdownText(new string('m', Reader.Limit + 1)));
        Assert.True(Reader.IsMarkdownText(new string('m', Reader.Limit)));
    }

    [Fact]
    public void MarkdownUsesTheCopiesOwnAddressForLinks()
    {
        var named = Reader.Requests(Page, true, ["/notes/named.md"]).First();
        var copy = Reader.Twin(Page, named, named.Address, "text/plain",
            "---\ntitle: Guide\n---\n\n## Step one\n\nDo [this](next).");
        Assert.NotNull(copy);
        Assert.Equal("Guide", copy.Title);
        Assert.Contains("id=\"step-one\"", copy.Html);
        Assert.Contains("href=\"https://www.example.test/notes/next\"", copy.Html);
    }
}
