// Generated from Tests/SearchTests/ShieldTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ShieldTests
{
    [global::Xunit.Fact]
    public void testAllowlistNormalizationAndParentMatching()
    {
        string suite = $"shield-allowlist-{(Guid.NewGuid())}";
        var settings = (new UserDefaults(suiteName: suite) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        try
        {
            var shield = new Shield(store: null, settings: settings);
            var site = (Shield.normalizedHost("  HTTPS://WWW.Example.COM.:8443/a?b=1  ") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            ((Action)(() => { var __swiftActual1 = site; var __swiftExpected1 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            ((Action)(() => { var __swiftActual2 = Shield.normalizedHost(" News.Example.com/path "); var __swiftExpected2 = "news.example.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
            global::Xunit.Assert.Null(Shield.normalizedHost("https:///path"));
            global::Xunit.Assert.Null(Shield.normalizedHost("just words"));
            shield.pause(site, true);
            shield.pause("news.example.com", true);
            shield.pause("com", true);
            foreach (var host in new[] { "example.com", "www.example.com", "news.example.com", "deep.news.example.com" })
            {
                global::Xunit.Assert.True((shield.isPaused(on: host)), host);
            }
            foreach (var host in new[] { "notexample.com", "example.com.evil.test", "elsewhere.com" })
            {
                global::Xunit.Assert.False((shield.isPaused(on: host)), host);
            }
            global::Xunit.Assert.False(shield.isPaused(on: null));
            shield.resumeBlocking(on: "deep.news.example.com");
            global::Xunit.Assert.False(shield.isPaused(on: "deep.news.example.com"));
            ((Action)(() => { var __swiftActual3 = settings.stringArray(forKey: "shield.paused"); var __swiftExpected3 = new[] { "com" }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        }
        finally
        {
            settings.removePersistentDomain(forName: suite);
        }
    }
}
