// Generated from Tests/SearchTests/ExtensionFetchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionFetchTests
{
    [global::Xunit.Fact]
    public void testHostOnlyCookieGoesToItsHostAlone()
    {
        var c = cookie(domain: "claude.ai");
        global::Xunit.Assert.True(sends(c, "https://claude.ai/api/bootstrap"));
        global::Xunit.Assert.False((sends(c, "https://www.claude.ai/")), "a host-only cookie isn't a subdomain's");
        global::Xunit.Assert.False(sends(c, "https://ai/"));
    }

    [global::Xunit.Fact]
    public void testDomainCookieGoesToTheDomainAndItsSubdomains()
    {
        var c = cookie(domain: ".chatgpt.com");
        global::Xunit.Assert.True(sends(c, "https://chatgpt.com/api/auth/session"));
        global::Xunit.Assert.True(sends(c, "https://ab.chatgpt.com/"));
        global::Xunit.Assert.True(sends(c, "https://a.b.chatgpt.com/"));
    }

    [global::Xunit.Fact]
    public void testLookalikeDomainsGetNothing()
    {
        global::Xunit.Assert.False(sends(cookie(domain: ".chatgpt.com"), "https://notchatgpt.com/"));
        global::Xunit.Assert.False(sends(cookie(domain: ".chatgpt.com"), "https://chatgpt.com.evil.example/"));
        global::Xunit.Assert.False(sends(cookie(domain: "claude.ai"), "https://evilclaude.ai/"));
        global::Xunit.Assert.False(sends(cookie(domain: "claude.ai"), "https://claude.ai.evil.example/"));
    }

    [global::Xunit.Fact]
    public void testHostCaseDoesNotMatter()
    {
        global::Xunit.Assert.True(sends(cookie(domain: "Claude.AI"), "https://CLAUDE.ai/"));
    }

    [global::Xunit.Fact]
    public void testPath()
    {
        var c = cookie(domain: "claude.ai", path: "/api");
        global::Xunit.Assert.True(sends(c, "https://claude.ai/api"));
        global::Xunit.Assert.True(sends(c, "https://claude.ai/api/bootstrap"));
        global::Xunit.Assert.False((sends(c, "https://claude.ai/apiary")), "a path prefix ends at a slash");
        global::Xunit.Assert.False(sends(c, "https://claude.ai/"));
        var slash = cookie(domain: "claude.ai", path: "/api/");
        global::Xunit.Assert.True(sends(slash, "https://claude.ai/api/bootstrap"));
        global::Xunit.Assert.False(sends(slash, "https://claude.ai/api"));
        global::Xunit.Assert.True((sends(cookie(domain: "claude.ai"), "https://claude.ai")), "no path is the root");
    }

    [global::Xunit.Fact]
    public void testSecureOnlyOverHTTPS()
    {
        var c = cookie(domain: "claude.ai", secure: true);
        global::Xunit.Assert.True(sends(c, "https://claude.ai/"));
        global::Xunit.Assert.False(sends(c, "http://claude.ai/"));
        global::Xunit.Assert.True(sends(cookie(domain: "localhost"), "http://localhost:8080/api"));
    }

    [global::Xunit.Fact]
    public void testExpiry()
    {
        global::Xunit.Assert.False(sends(cookie(domain: "claude.ai", expires: now.addingTimeInterval((-1))), "https://claude.ai/"));
        global::Xunit.Assert.False(sends(cookie(domain: "claude.ai", expires: now), "https://claude.ai/"));
        global::Xunit.Assert.True(sends(cookie(domain: "claude.ai", expires: now.addingTimeInterval(60)), "https://claude.ai/"));
        global::Xunit.Assert.True((sends(cookie(domain: "claude.ai"), "https://claude.ai/")), "a session cookie has no expiry");
    }

    private readonly HashSet<string> suffixes = new[] { "com", "ai", "co.uk", "uk", "github.io", "io" };

    [global::Xunit.Fact]
    public void testAResponseSetsOnlyItsOwnDomain()
    {
        global::Xunit.Assert.True((accepts("s=1; Path=/", from: "https://claude.ai/api")), "host-only, its own host");
        global::Xunit.Assert.True(accepts("s=1; Path=/; Domain=claude.ai", from: "https://claude.ai/"));
        global::Xunit.Assert.True((accepts("s=1; Path=/; Domain=.claude.ai", from: "https://www.claude.ai/")), "a domain the host is under");
        global::Xunit.Assert.False((accepts("s=1; Path=/; Domain=google.com", from: "https://evil.example/")), "never another site's");
        global::Xunit.Assert.False((accepts("s=1; Path=/; Domain=www.claude.ai", from: "https://claude.ai/")), "never a name under the host");
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=evilclaude.ai", from: "https://claude.ai/"));
    }

    [global::Xunit.Fact]
    public void testNeverAPublicSuffix()
    {
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=com", from: "https://evil.com/"));
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=.com", from: "https://evil.com/"));
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=co.uk", from: "https://evil.co.uk/"));
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=github.io", from: "https://evil.github.io/"));
        global::Xunit.Assert.True(accepts("s=1; Path=/; Domain=evil.github.io", from: "https://a.evil.github.io/"));
        global::Xunit.Assert.False((accepts("s=1; Path=/; Domain=claude.ai", from: "https://www.claude.ai/", list: false)), "with no list to tell, a named domain is taken only when it is the host");
        global::Xunit.Assert.True(accepts("s=1; Path=/; Domain=claude.ai", from: "https://claude.ai/", list: false));
    }

    [global::Xunit.Fact]
    public void testAnAddressTakesHostOnlyCookies()
    {
        global::Xunit.Assert.True(accepts("s=1; Path=/", from: "http://127.0.0.1:8080/"));
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=127.0.0.1", from: "http://127.0.0.1/"));
        global::Xunit.Assert.False((accepts("s=1; Path=/; Domain=0.0.1", from: "http://127.0.0.1/")), "never an address's suffix");
        global::Xunit.Assert.False(accepts("s=1; Path=/; Domain=1", from: "http://10.0.0.1/"));
    }

    [global::Xunit.Fact]
    public void testSecureOnlyFromHTTPS()
    {
        global::Xunit.Assert.True(accepts("s=1; Path=/; Secure", from: "https://claude.ai/"));
        global::Xunit.Assert.False(accepts("s=1; Path=/; Secure", from: "http://claude.ai/"));
    }

    [global::Xunit.Fact]
    public void testPrefixes()
    {
        global::Xunit.Assert.True(accepts("__Host-s=1; Path=/; Secure", from: "https://claude.ai/"));
        global::Xunit.Assert.False((accepts("__Host-s=1; Path=/", from: "https://claude.ai/")), "__Host- needs Secure");
        global::Xunit.Assert.False((accepts("__Host-s=1; Path=/; Secure; Domain=claude.ai", from: "https://claude.ai/")), "__Host- names no Domain");
        global::Xunit.Assert.False((accepts("__Host-s=1; Path=/api; Secure", from: "https://claude.ai/api")), "__Host- is Path=/");
        global::Xunit.Assert.True(accepts("__Secure-s=1; Path=/; Secure", from: "https://claude.ai/"));
        global::Xunit.Assert.False((accepts("__Secure-s=1; Path=/", from: "https://claude.ai/")), "__Secure- needs Secure");
        global::Xunit.Assert.False((accepts("__Secure-s=1; Path=/; Secure", from: "http://claude.ai/")), "and https");
    }

    [global::Xunit.Fact]
    public void testPlainHTTPLeavesSecureCookiesAlone()
    {
        var stored = cookie("s", domain: "claude.ai", secure: true);
        global::Xunit.Assert.False((accepts("s=2; Path=/", from: "http://claude.ai/", stored: new[] { stored })), "not replaced over http");
        global::Xunit.Assert.False((accepts("s=; Path=/; Max-Age=0", from: "http://claude.ai/", stored: new[] { stored })), "nor removed");
        global::Xunit.Assert.False((accepts("s=2; Path=/; Domain=.claude.ai", from: "http://www.claude.ai/", stored: new[] { stored })), "from under it either");
        global::Xunit.Assert.True((accepts("s=2; Path=/", from: "https://claude.ai/", stored: new[] { stored })), "https may");
        global::Xunit.Assert.True((accepts("t=2; Path=/", from: "http://claude.ai/", stored: new[] { stored })), "another name may");
        global::Xunit.Assert.True((accepts("s=2; Path=/", from: "http://other.example/", stored: new[] { stored })), "another site's may");
    }

    [global::Xunit.Fact]
    public void testRemovalsFollowTheSameRules()
    {
        global::Xunit.Assert.False((accepts("s=; Path=/; Domain=google.com; Max-Age=0", from: "https://evil.example/")), "no removing another site's");
        global::Xunit.Assert.False(accepts("s=; Path=/; Domain=com; Max-Age=0", from: "https://evil.com/"));
        global::Xunit.Assert.True(accepts("s=; Path=/; Max-Age=0", from: "https://claude.ai/"));
    }

    [global::Xunit.Fact]
    public void testMethods()
    {
        foreach (var method in new[] { "GET", "POST", "PUT", "DELETE", "PATCH", "OPTIONS", "HEAD", "PROPFIND" })
        {
            global::Xunit.Assert.True((ExtensionFetch.allowed(method: method)), method);
        }
        foreach (var method in new[] { "CONNECT", "TRACE", "TRACK", "connect", "GE T", "GET\r\nX: 1", "", "G(ET" })
        {
            global::Xunit.Assert.False((ExtensionFetch.allowed(method: method)), method);
        }
    }

    [global::Xunit.Fact]
    public void testForbiddenHeaders()
    {
        foreach (var name in new[] { "Cookie", "Host", "Origin", "Accept-Charset", "X-HTTP-Method", "X-HTTP-Method-Override", "X-Method-Override", "Sec-Fetch-Site", "Proxy-Authorization", "Content-Length" })
        {
            global::Xunit.Assert.False((ExtensionFetch.sendable(name)), name);
        }
        foreach (var name in new[] { "Content-Type", "Authorization", "X-Custom", "Accept" })
        {
            global::Xunit.Assert.True((ExtensionFetch.sendable(name)), name);
        }
    }

    [global::Xunit.Fact]
    public void testHeaderNamesAreTokensOnly()
    {
        global::Xunit.Assert.False(ExtensionFetch.sendable("X\r\nOrigin"));
        global::Xunit.Assert.False(ExtensionFetch.sendable("Cookie "));
        global::Xunit.Assert.False(ExtensionFetch.sendable(""));
        global::Xunit.Assert.True(ExtensionFetch.sendable("X-Custom"));
        global::Xunit.Assert.False(ExtensionFetch.sendable("cookie"));
    }

    [global::Xunit.Fact]
    public void testBreaksLine()
    {
        global::Xunit.Assert.True((ExtensionFetch.breaksLine("a\r\nb")), "CRLF is one Character to Swift");
        global::Xunit.Assert.True(ExtensionFetch.breaksLine("a\nb"));
        global::Xunit.Assert.True(ExtensionFetch.breaksLine("a\u0000b"));
        global::Xunit.Assert.False(ExtensionFetch.breaksLine("plain value"));
    }

    [global::Xunit.Fact]
    public void testRegexQuantifierCount()
    {
        global::Xunit.Assert.False((ExtensionFetch.regexAllowed((new String(repeating: "a?", count: 20) + String)(repeating: "a", count: 20))), "a?ⁿaⁿ");
        global::Xunit.Assert.True(ExtensionFetch.regexAllowed("^https?://(www\\.)?example\\.com/v[0-9]{1,3}/"));
    }
}
