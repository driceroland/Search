// Generated from Tests/SearchTests/FilterRulesWebKitMatchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FilterRulesWebKitMatchTests
{
    private sealed class Recorder : NSObject, WKURLSchemeHandler
    {
        public List<string> seen = new List<string> {  };

        public void webView(WKWebView webView, WKURLSchemeTask stop)
        {
        }
    }

    [global::Xunit.Fact]
    public async Task testDomainOnlyExceptionDoesNotReachIntoUserinfo()
    {
        var seen = await loaded(rules: "||tracker.invalid^\n@@||good.invalid^", page: "probe://page.invalid/", requests: new[] { "probe://good.invalid:x@tracker.invalid/m", "probe://good.invalid/n" });
        global::Xunit.Assert.True(seen.contains((__swiftArg3_0) => __swiftArg3_0.hasSuffix("/n")));
        global::Xunit.Assert.False((seen.contains((__swiftArg4_0) => __swiftArg4_0.hasSuffix("/m"))), $"exception for good.invalid let tracker.invalid through: {(seen.sorted())}");
    }

    [global::Xunit.Fact]
    public async Task testDomainOptionReachesSubdomainsInWebKit()
    {
        var blocked = await loaded(rules: "||ads.invalid^$domain=site.invalid", page: "probe://www.site.invalid/", requests: new[] { "probe://ads.invalid/a" });
        global::Xunit.Assert.False((blocked.contains((__swiftArg5_0) => __swiftArg5_0.hasSuffix("/a"))), $"$domain=site.invalid should block on www.site.invalid: {(blocked.sorted())}");
        var bare = await loaded(rules: "||ads.invalid^$domain=site.invalid", page: "probe://site.invalid/", requests: new[] { "probe://ads.invalid/a" });
        global::Xunit.Assert.False((bare.contains((__swiftArg6_0) => __swiftArg6_0.hasSuffix("/a"))), $"$domain=site.invalid should block on site.invalid itself: {(bare.sorted())}");
        var other = await loaded(rules: "||ads.invalid^$domain=site.invalid", page: "probe://notsite.invalid/", requests: new[] { "probe://ads.invalid/a" });
        global::Xunit.Assert.True((other.contains((__swiftArg7_0) => __swiftArg7_0.hasSuffix("/a"))), "$domain=site.invalid should not block on notsite.invalid");
        var excepted = await loaded(rules: "||ads.invalid^$domain=~site.invalid", page: "probe://www.site.invalid/", requests: new[] { "probe://ads.invalid/a" });
        global::Xunit.Assert.True((excepted.contains((__swiftArg8_0) => __swiftArg8_0.hasSuffix("/a"))), "$domain=~site.invalid should not block on www.site.invalid");
    }
}
