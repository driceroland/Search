using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ExtensionSitePatternsTests
{
    [Theory]
    [InlineData("https://*.example.test/*", "https://example.test/", true)]
    [InlineData("https://*.example.test/*", "https://a.b.example.test:8443/path", true)]
    [InlineData("https://*.example.test./*", "https://a.b.example.test./path", true)]
    [InlineData("https://*.example.test/*", "https://notexample.test/path", false)]
    [InlineData("https://*.example.test/*", "https://example.test.evil.test/path", false)]
    [InlineData("https://*.example.test/*", "http://www.example.test/path", false)]
    [InlineData("https://example.test/*", "https://www.example.test/path", false)]
    [InlineData("https://example.test/*", "https://example.test@elsewhere.test/", false)]
    [InlineData("*://localhost:8765/*", "http://localhost:8765/", true)]
    [InlineData("*://localhost:8765/*", "https://localhost:8764/", false)]
    [InlineData("*://127.0.0.1:*/*", "https://127.0.0.1:8765/", true)]
    [InlineData("http://[::1]:8765/*", "http://[::1]:8765/", true)]
    [InlineData("http://[::1]/*", "http://[::1]:8765/", true)]
    [InlineData("https://xn--caf-dma.test/*", "https://café.test/", true)]
    [InlineData("<all_urls>", "http://127.0.0.1/", true)]
    [InlineData("<all_urls>", "file:///w:/local.html", false)]
    [InlineData("*://*/*", "chrome-extension://abcdefghijklmnopabcdefghijklmnop/page.html", false)]
    [InlineData("https://exa*mple.test/*", "https://example.test/", false)]
    [InlineData("https://example.test:bad/*", "https://example.test/", false)]
    [InlineData("https://example.test", "https://example.test/", false)]
    public void MatchesWebsiteAuthorities(string pattern, string address, bool expected)
    {
        var access = new ExtensionSiteAccess { RequiredHosts = [pattern] };
        Assert.Equal(expected, access.RequestsFor(new Uri(address)).HasFlag(ExtensionSiteRequests.RequiredHost));
    }

    [Theory]
    [InlineData("http://127.0.0.1/items/public?view=1", true)]
    [InlineData("http://127.0.0.1/items/public?view=", true)]
    [InlineData("http://127.0.0.1/items/public?view=1#ref", false)]
    [InlineData("http://127.0.0.1/items/public#ref", false)]
    [InlineData("http://127.0.0.1/items/private?view=1", false)]
    [InlineData("http://127.0.0.1/items/public?view=12", false)]
    [InlineData("http://127.0.0.1/items/public?view=X", false)]
    [InlineData("http://127.0.0.1/ITEMS/public?view=1", false)]
    public void AppliesContentScriptPathsQueriesAndFilters(string address, bool expected)
    {
        var access = ExtensionSiteAccessTests.Parse("""
            {"content_scripts":[{
              "matches":["http://127.0.0.1/items/*?view=*"],
              "exclude_matches":["http://127.0.0.1/items/private*"],
              "include_globs":["*view=?"], "exclude_globs":["*view=X"]
            }]}
            """);
        Assert.Equal(expected, access.RequestsFor(new Uri(address)).HasFlag(ExtensionSiteRequests.ContentScript));
    }

    [Theory]
    [InlineData("http://127.0.0.1/caf%C3%A9", true)]
    [InlineData("http://127.0.0.1/caf%C3%A9/read", true)]
    [InlineData("http://127.0.0.1/caf%C3%A9s", false)]
    public void HandlesInternationalPathsAndDirectoryPatterns(string address, bool expected)
    {
        var access = ExtensionSiteAccessTests.Parse("""
            {"content_scripts":[{"matches":["http://127.0.0.1/café/*"]}]}
            """);
        Assert.Equal(expected, access.RequestsFor(new Uri(address)).HasFlag(ExtensionSiteRequests.ContentScript));
    }
}
