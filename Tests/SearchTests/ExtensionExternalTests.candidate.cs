// Generated from Tests/SearchTests/ExtensionExternalTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionExternalTests
{
    [global::Xunit.Fact]
    public void testExactHost()
    {
        global::Xunit.Assert.True(lists("https://example.com/*", "https://EXAMPLE.COM"));
        global::Xunit.Assert.False(lists("https://example.com/*", "https://www.example.com/"));
        global::Xunit.Assert.False(lists("https://example.com/*", "https://example.com.other.org/"));
    }

    [global::Xunit.Fact]
    public void testWildcardHostIncludesBaseAndSubdomains()
    {
        global::Xunit.Assert.True(lists("https://*.example.com/*", "https://example.com/"));
        global::Xunit.Assert.True(lists("https://*.example.com/*", "https://one.two.example.com/"));
        global::Xunit.Assert.False(lists("https://*.example.com/*", "https://notexample.com/"));
        global::Xunit.Assert.False(lists("https://*.com/*", "https://example.com/"));
    }

    [global::Xunit.Fact]
    public void testSchemes()
    {
        global::Xunit.Assert.True(lists("*://example.com/*", "http://example.com/"));
        global::Xunit.Assert.True(lists("*://example.com/*", "https://example.com/"));
        global::Xunit.Assert.True(lists("http://example.com/*", "http://example.com/"));
        global::Xunit.Assert.False(lists("*://example.com/*", "ftp://example.com/"));
        global::Xunit.Assert.False(lists("http://example.com/*", "https://example.com/"));
        global::Xunit.Assert.False(lists("https://example.com/*", "http://example.com/"));
    }

    [global::Xunit.Fact]
    public void testPorts()
    {
        global::Xunit.Assert.True(lists("http://example.com:8080/*", "http://example.com:8080/"));
        global::Xunit.Assert.False(lists("http://example.com:8080/*", "http://example.com:9000/"));
        global::Xunit.Assert.False(lists("http://example.com:8080/*", "http://example.com/"));
        global::Xunit.Assert.True(lists("http://example.com/*", "http://example.com:9000/"));
        global::Xunit.Assert.True(lists("http://example.com:*/*", "http://example.com/"));
        global::Xunit.Assert.True(lists("http://example.com:*/*", "http://example.com:9000/"));
        global::Xunit.Assert.False(lists("https://example.com:443/*", "https://example.com:443/"));
        global::Xunit.Assert.True(lists("http://[::1]/*", "http://[::1]:8080/"));
        global::Xunit.Assert.True(lists("http://[::1]:8080/*", "http://[::1]:8080/"));
    }

    [global::Xunit.Fact]
    public void testPathGlobIncludesQueryAndUsesLiteralPunctuation()
    {
        string pattern = "https://example.com/watch/*/chat?room=*.tv";
        global::Xunit.Assert.True(lists(pattern, "https://example.com/watch/a/b/chat?room=news.tv#latest"));
        global::Xunit.Assert.False(lists(pattern, "https://example.com/watch/a/chat"));
        global::Xunit.Assert.False(lists(pattern, "https://example.com/watch/a/chat?room=newsXtv"));
        global::Xunit.Assert.False(lists(pattern, "https://example.com/watch/a/chat?room=news.tv&volume=1"));
        global::Xunit.Assert.True(lists("https://example.com/a%2Fb?q=a%20b", "https://example.com/a%2Fb?q=a%20b"));
        global::Xunit.Assert.False(lists("https://example.com/a/b*", "https://example.com/a%2Fb"));
        global::Xunit.Assert.True(lists("https://example.com/", "https://example.com?#top"));
        global::Xunit.Assert.False(lists("https://example.com", "https://example.com/"));
        global::Xunit.Assert.True(lists("https://example.com/a**b*c", "https://example.com/abc"));
        global::Xunit.Assert.False(lists("https://example.com/ab*bc", "https://example.com/abc"));
        global::Xunit.Assert.False(lists("https://example.com/a*b*c", "https://example.com/acb"));
    }
}
