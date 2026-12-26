// Generated from Tests/SearchTests/ExtensionSitePatternsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionSitePatternsTests
{
    private List<bool> reach(List<WKWebExtension.MatchPattern> patterns)
    {
        return Self.urls.map((url) => patterns.contains((__swiftArg2_0) => __swiftArg2_0.matches(url)));
    }

    private (List<WKWebExtension.MatchPattern> before, List<WKWebExtension.MatchPattern> after) someSites(List<string> asked, List<string> hosts)
    {
        var asked = set(asked);
        var before = hosts.flatMap((__swiftArg4_0) => SiteAccess.narrowed(asked, on: __swiftArg4_0, subdomains: true));
        return (before, Extensions.fewest(before));
    }

    private static readonly List<(string, List<string>, List<string>)> cases = new List<(string, List<string>, List<string>)> { ("every site, a site and its subdomain named", new[] { "<all_urls>" }, new[] { "example.com", "news.example.com" }), ("*.example.com and www.example.com", new[] { "https://*.example.com/*", "https://www.example.com/*", "http://example.com/*" }, new[] { "example.com" }), ("www named on its own", new[] { "https://*.example.com/*", "https://www.example.com/*" }, new[] { "www.example.com", "example.com" }), ("paths under a site", new[] { "*://example.com/a/*", "*://example.com/*", "*://*.example.com/news/*" }, new[] { "example.com" }), ("a bare host doesn't cover a wildcard's paths", new[] { "https://example.com/*", "https://*.example.com/news/*" }, new[] { "example.com" }), ("addresses and one-word hosts, ports aside", new[] { "*://*/*" }, new[] { "127.0.0.1", "localhost", "example.com" }), ("narrower than the site", new[] { "https://mail.example.com/inbox/*", "https://*.news.example.com/*", "https://other.test/a/*" }, new[] { "example.com", "other.test" }), ("http and https kept apart", new[] { "http://*/*", "https://example.com/*", "https://*/*" }, new[] { "example.com", "other.test" }), ("scheme wildcard beside a scheme", new[] { "*://*.example.com/*", "https://www.example.com/a/*" }, new[] { "example.com" }), ("unrelated site named", new[] { "https://*.example.com/*" }, new[] { "other.test", "example.com" }), ("overlapping hosts named twice", new[] { "*://*/*", "*://*.news.example.com/a/*" }, new[] { "news.example.com", "deep.news.example.com", "example.com" }), ("steam", new[] { "*://*.steampowered.com/*", "*://steamcommunity.com/*", "*://*.isthereanydeal.com/", "*://store.steampowered.com/app/*", "*://store.steampowered.com/app/?*", "*://store.steampowered.com/sub/*", "*://steamcommunity.com/id/*", "*://steamcommunity.com/profiles/*", "https://store.steampowered.com/*" }, new[] { "steampowered.com", "steamcommunity.com", "isthereanydeal.com" }) };

    [global::Xunit.Fact]
    public void testCoversComparesHostsWithTheirWildcard()
    {
        WKWebExtension.MatchPattern pattern(string text)
        {
            return new WKWebExtension.MatchPattern(@string: text);
        }
        global::Xunit.Assert.True(Extensions.covers(pattern("https://*.example.com/*"), pattern("https://news.example.com/a/*")));
        global::Xunit.Assert.True(Extensions.covers(pattern("https://*.example.com/*"), pattern("https://*.news.example.com/*")));
        global::Xunit.Assert.True(Extensions.covers(pattern("https://example.com/*"), pattern("https://example.com/a/*")));
        global::Xunit.Assert.False((Extensions.covers(pattern("https://example.com/*"), pattern("https://*.example.com/news/*"))), "WebKit's own matches says yes, but it reaches news.example.com");
        global::Xunit.Assert.False(Extensions.covers(pattern("https://*.example.com/*"), pattern("https://notexample.com/*")));
        global::Xunit.Assert.True(Extensions.covers(pattern("*://*.example.com/*"), pattern("https://example.com/*")));
        global::Xunit.Assert.True(Extensions.covers(pattern("*://*.example.com/*"), pattern("http://news.example.com/a/*")));
        global::Xunit.Assert.True(Extensions.covers(pattern("<all_urls>"), pattern("https://example.com/a/*")));
        global::Xunit.Assert.True(Extensions.covers(pattern("<all_urls>"), pattern("*://*/*")));
        global::Xunit.Assert.False(Extensions.covers(pattern("<all_urls>"), pattern("file:///*")));
        global::Xunit.Assert.False(Extensions.covers(pattern("<all_urls>"), pattern("ftp://example.com/*")));
        global::Xunit.Assert.False(Extensions.covers(pattern("*://*/*"), pattern("file:///*")));
        global::Xunit.Assert.False(Extensions.covers(pattern("*://*/*"), pattern("ftp://example.com/*")));
        global::Xunit.Assert.False(Extensions.covers(pattern("*://*/*"), pattern("<all_urls>")));
        global::Xunit.Assert.False(Extensions.covers(pattern("https://example.com/a/*"), pattern("https://example.com/*")));
        global::Xunit.Assert.False(Extensions.covers(pattern("https://*/*"), pattern("<all_urls>")));
    }

    private static readonly List<List<string>> steamContent = (__swiftArg10_0) => { var store = new[] { "app", "sub", "bundle", "agecheck", "wishlist", "cart", "search", "account", "points", "charts", "explore", "tag", "genre", "category", "publisher", "developer", "franchise", "curator", "sale", "news" }; var community = new[] { "id", "profiles", "groups", "market", "app", "sharedfiles", "workshop", "tradeoffer", "stats", "games" }; List<string> variants(string @base) {     return new[] { $"{(@base)}/*", $"{(@base)}?*", $"{(@base)}/", $"{(@base)}/?*" }; } return ((store.map((__swiftArg11_0) => variants($"*://store.steampowered.com/{(__swiftArg11_0)}")) + community.map)((__swiftArg12_0) => variants($"*://steamcommunity.com/{(__swiftArg12_0)}")) + new[] { new[] { "*://store.steampowered.com/*", "*://steamcommunity.com/*" } }); }();

    private List<WKWebExtension.MatchPattern> granted(WKWebExtensionContext context)
    {
        return new Array(context.grantedPermissionMatchPatterns.keys);
    }
}
