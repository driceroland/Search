using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AtRestTests
{
    [Theory]
    [InlineData("https://www.news.bbc.co.uk:443/a", "news.", "bbc.co.uk", "")]
    [InlineData("https://www.build.user.github.io:8443/a", "build.", "user.github.io", ":8443")]
    [InlineData("https://www.com/", "", "www.com", "")]
    [InlineData("https://user:pass@news.example.com./page", "news.", "example.com", "")]
    [InlineData("https://[2001:db8::1]:8080/", "", "[2001:db8::1]", ":8080")]
    public void SeparatesTheRegistrableDomainFromTheSubdomainAndPort(string url, string lead, string name, string tail)
    {
        var result = AtRest.Said(new Uri(url), always: true);
        Assert.Equal(new AtRest(AtRest.Kind.Secure, lead, name, tail), result);
        Assert.Null(AtRest.Said(new Uri(url), always: false));
    }

    [Theory]
    [InlineData("http://localhost:3000", "localhost:3000", false)]
    [InlineData("http://dev.localhost:80", "dev.localhost", false)]
    [InlineData("http://127.7.0.1", "127.7.0.1", false)]
    [InlineData("http://[::1]:1234/", "[::1]:1234", false)]
    [InlineData("http://127.0.0.1.example.com/", "Not secure — 127.0.0.1.example.com", true)]
    [InlineData("http://192.168.1.1/", "Not secure — 192.168.1.1", true)]
    [InlineData("http://example.com:8080/a", "Not secure — example.com:8080", true)]
    public void WarnsForPlainHttpAwayFromLoopback(string url, string spoken, bool warns)
    {
        var address = new Uri(url);
        Assert.Equal(spoken, AtRest.Of(address)?.Text);
        Assert.Equal(warns, AtRest.Said(address, always: false) != null);
    }

    [Fact]
    public void KeepsLookAlikesInPunycodeEvenWhenOnlyTheSubdomainLooksLikeSomethingElse()
    {
        var lookalike = new Uri("https://аррӏе.example.com/");
        var unsafeRest = Assert.IsType<AtRest>(AtRest.Said(lookalike, always: false));
        Assert.Equal("xn--80ak6aa92e.", unsafeRest.Lead);
        Assert.Equal("example.com", unsafeRest.Name);
        var safe = new Uri("https://www.xn--r8jz45g.jp/");
        if (InternationalDomain.CanCheckDisplay)
        {
            Assert.Equal("例え.jp", AtRest.Of(safe)?.Name);
            Assert.Null(AtRest.Said(safe, always: false));
        }
        else Assert.Equal("xn--r8jz45g.jp", AtRest.Said(safe, always: false)?.Name);
    }

    [Theory]
    [InlineData("file:///W:/Projects/My%20report.pdf", "My report.pdf", AtRest.Kind.File)]
    [InlineData("file:///W:/", "File", AtRest.Kind.File)]
    [InlineData("chrome-extension://extension/page.html", "Extension page", AtRest.Kind.Other)]
    [InlineData("data:text/plain,https://example.com", "Not a website", AtRest.Kind.Other)]
    public void NamesFilesAndOtherPagesWithoutTreatingThemAsSites(string url, string name, AtRest.Kind kind)
    {
        var address = new Uri(url);
        Assert.Equal(new AtRest(kind, "", name, ""), AtRest.Said(address, always: true));
        Assert.Null(AtRest.Said(address, always: false));
        Assert.Null(AtRest.Said(new Uri(Address.Blank), always: true));
    }
}
