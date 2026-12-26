using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SelectedAddressTests
{
    [Theory]
    [InlineData("example.com", "https://example.com/")]
    [InlineData("  www.example.com/docs?x=1 \n", "https://www.example.com/docs?x=1")]
    [InlineData("http://example.com/a", "http://example.com/a")]
    [InlineData("localhost:3000/x", "http://localhost:3000/x")]
    [InlineData("printer.local", "http://printer.local/")]
    [InlineData("example.com.", "https://example.com/")]
    [InlineData("(example.com)", "https://example.com/")]
    [InlineData("“example.com/docs”,", "https://example.com/docs")]
    [InlineData("<https://example.com/a>", "https://example.com/a")]
    [InlineData("en.wikipedia.org/wiki/Swift_(language)", "https://en.wikipedia.org/wiki/Swift_(language)")]
    [InlineData("example.com/a-very-\nlong-path", "https://example.com/a-very-long-path")]
    [InlineData("See example.com/docs for more.", "https://example.com/docs")]
    [InlineData("Read https://example.com/a and then https://example.com/a again", "https://example.com/a")]
    [InlineData("It runs at localhost:3000/x now", "http://localhost:3000/x")]
    [InlineData("The router is 192.168.1.1/admin.", "http://192.168.1.1/admin")]
    public void OneAddress(string text, string expected) => Assert.Equal(expected, SelectedAddress.Url(text)?.AbsoluteUri);

    [Theory]
    [InlineData("")]
    [InlineData("hello world")]
    [InlineData("version 1.2.3")]
    [InlineData("I wrote it in Node.js today")]
    [InlineData("todo")]
    [InlineData("someone@example.com")]
    [InlineData("mailto:someone@example.com")]
    [InlineData("javascript:alert(1)")]
    [InlineData("file:///etc/passwd")]
    [InlineData("https://user:password@example.com/")]
    [InlineData("example.com or example.org")]
    [InlineData("example.com/#one or example.com/#two")]
    public void NoAddress(string text) => Assert.Null(SelectedAddress.Url(text));

    [Fact]
    public void MenuLabels()
    {
        Assert.Null(SelectedAddress.Url("example.com/" + new string('x', 2048)));
        Assert.Equal("Go to example.com", SelectedAddress.Title(new Uri("https://example.com/")));
        Assert.Equal("Go to example.com/docs", SelectedAddress.Title(new Uri("https://example.com/docs")));
        var label = SelectedAddress.Title(new Uri("https://example.com/" + new string('x', 80) + "/docs"));
        Assert.Contains("…", label);
        Assert.EndsWith("/docs", label);
        Assert.Equal("Go to ".Length + 40, label.Length);
    }
}
