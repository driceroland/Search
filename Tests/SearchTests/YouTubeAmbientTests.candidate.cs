// Generated from Tests/SearchTests/YouTubeAmbientTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class YouTubeAmbientTests
{
    [global::Xunit.Fact]
    public void testCopiesWatchOffAndKeepsOtherPreferencesInOrder()
    {
        ((Action)(() => { var __swiftActual1 = YouTubeAmbient.withShortsChoice("tz=UTC&f6=400&f7=140&f4=8&f5=10"); var __swiftExpected1 = "tz=UTC&f6=400&f7=10140&f4=8&f5=10"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = YouTubeAmbient.withShortsChoice("f7=8140"); var __swiftExpected2 = "f7=10140"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testCopiesWatchOn()
    {
        ((Action)(() => { var __swiftActual3 = YouTubeAmbient.withShortsChoice("f7=150"); var __swiftExpected3 = "f7=18150"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testKeepsAnExistingShortsChoice()
    {
        foreach (var flags in new[] { "10140", "18140", "10150" })
        {
            global::Xunit.Assert.True((YouTubeAmbient.withShortsChoice($"f7={(flags)}")) is null, flags);
        }
    }

    [global::Xunit.Fact]
    public void testRequiresAnExplicitWatchChoice()
    {
        foreach (var pref in new[] { "f7=100", "f7=110", "tz=UTC&f6=400", "f7=140junk", "f7=+140", "f7=", "" })
        {
            global::Xunit.Assert.True((YouTubeAmbient.withShortsChoice(pref)) is null, pref);
        }
    }

    [global::Xunit.Fact]
    public void testPicksTheDomainCookieOverAHostOnlyOne()
    {
        var hostOnly = cookie("f7=150", domain: "www.youtube.com");
        var domain = cookie("f7=140");
        foreach (var cookies in new[] { new[] { hostOnly, domain }, new[] { domain, hostOnly } })
        {
            var updated = (YouTubeAmbient.update(cookies, host: "www.youtube.com") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            ((Action)(() => { var __swiftActual8 = updated.domain; var __swiftExpected8 = ".youtube.com"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
            ((Action)(() => { var __swiftActual9 = updated.value; var __swiftExpected9 = "f7=10140"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        }
    }

    [global::Xunit.Fact]
    public void testOnlyAPrefThePageSees()
    {
        global::Xunit.Assert.Null(YouTubeAmbient.update(new[] { cookie("f7=140", domain: ".example.com") }, host: "www.youtube.com"));
        global::Xunit.Assert.Null(YouTubeAmbient.update(new[] { cookie("f7=140", domain: "m.youtube.com") }, host: "www.youtube.com"));
        global::Xunit.Assert.Null(YouTubeAmbient.update(new[] { cookie("f7=10140") }, host: "www.youtube.com"));
        ((Action)(() => { var __swiftActual10 = YouTubeAmbient.update(new[] { cookie("f7=140", domain: "fixture.test") }, host: "fixture.test")?.value; var __swiftExpected10 = "f7=10140"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testStandInHostPosts()
    {
        var settings = Store.settings;
        string key = "test.youtubeHosts";
        var previous = settings.@object(forKey: key);
        settings.set(new[] { "fixture.test" }, forKey: key);
        try
        {
            ((Action)(() => { var __swiftActual13 = posts(run(cookie: "PREF=f7=140", host: "fixture.test")); var __swiftExpected13 = new[] { new[] { "f7=140" } }; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        }
        finally
        {
            settings.set(previous, forKey: key);
        }
    }

    [global::Xunit.Fact]
    public void testNavigationReadsTheLatestCookie()
    {
        var context = run(cookie: "");
        context.evaluateScript("cookie = 'PREF=f7=140'; listeners['yt-navigate-start']();");
        ((Action)(() => { var __swiftActual14 = posts(context); var __swiftExpected14 = new[] { new[] { "f7=140" } }; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
    }
}
