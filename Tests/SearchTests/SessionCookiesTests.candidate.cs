// Generated from Tests/SearchTests/SessionCookiesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SessionCookiesTests
{
    [global::Xunit.Fact]
    public void testACookieComesBackAsItWas()
    {
        var original = cookie("sid", secure: true, httpOnly: true, domain: ".example.com", path: "/app", sameSite: "strict");
        var saved = (new SavedCookie(original) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var data = new JSONEncoder().encode(new SavedCookies(saved: DateTimeOffset.UtcNow, cookies: new[] { saved }));
        var back = (new JSONDecoder().decode(SavedCookies.self, from: data).fresh().first ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = back.name; var __swiftExpected1 = "sid"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = back.value; var __swiftExpected2 = "v-sid"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = back.domain; var __swiftExpected3 = ".example.com"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = back.path; var __swiftExpected4 = "/app"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        global::Xunit.Assert.True(back.isSecure);
        global::Xunit.Assert.True(back.isHTTPOnly);
        global::Xunit.Assert.True((back.isSessionOnly), "brought back as a session cookie, not made to last");
        global::Xunit.Assert.Null(back.expiresDate);
        ((Action)(() => { var __swiftActual5 = back.sameSitePolicy?.rawValue.lowercased(); var __swiftExpected5 = "strict"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testAStaleCopyNeverGoesOutBesideTheJarsOwn()
    {
        var later = DateTimeOffset.UtcNow.addingTimeInterval((400 * 86400));
        var present = new[] { cookie("ROT", expires: later, secure: true, domain: ".video.test"), cookie("ROTCC", expires: later, domain: ".accounts.test"), cookie("pref", expires: later, domain: "shop.test", path: "/") };
        var back = new[] { cookie("ROT", secure: true, domain: "video.test"), cookie("ROT", secure: true, domain: "www.video.test"), cookie("ROTCC", domain: ".accounts.test", path: "/signin"), cookie("ROTCC", domain: ".ACCOUNTS.test"), cookie("pref", domain: "shop.test", path: "/cart"), cookie("ROT", domain: "othervideo.test"), cookie("pref", domain: "shop.test.example"), cookie("visit", domain: ".video.test") };
        var restored = SavedCookies.missing(back, from: present).map((__swiftArg8_0) => $"{(__swiftArg8_0.name)}@{(__swiftArg8_0.domain)}{(__swiftArg8_0.path)}");
        ((Action)(() => { var __swiftActual9 = restored; var __swiftExpected9 = new[] { "ROT@othervideo.test/", "pref@shop.test.example/", "visit@.video.test/" }; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }

    [global::Xunit.Fact]
    public void testCookiesGoOutTogetherOnlyWhereTheyOverlap()
    {
        global::Xunit.Assert.False(SavedCookies.sentTogether(cookie("a", path: "/one"), cookie("a", path: "/two")));
        global::Xunit.Assert.False((SavedCookies.sentTogether(cookie("a", path: "/app"), cookie("a", path: "/application"))), "/application isn't under /app");
        global::Xunit.Assert.True(SavedCookies.sentTogether(cookie("a", path: "/app"), cookie("a", path: "/app/inbox")));
        global::Xunit.Assert.True((SavedCookies.sentTogether(cookie("a", path: ""), cookie("a", path: "/x"))), "no path is /");
        global::Xunit.Assert.True(SavedCookies.sentTogether(cookie("a", domain: "a.b.test"), cookie("a", domain: ".test")));
        global::Xunit.Assert.False(SavedCookies.sentTogether(cookie("a", domain: "b.test"), cookie("a", domain: "ab.test")));
    }

    [global::Xunit.Fact]
    public void testAScrollArmsOnceASecond()
    {
        var start = new Date(timeIntervalSince1970: 1_000);
        global::Xunit.Assert.True(CookiePolls.scrollArms(last: null, now: start));
        global::Xunit.Assert.False(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(0.01)));
        global::Xunit.Assert.False(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(0.99)));
        global::Xunit.Assert.True(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(CookiePolls.scrollEvery)));
        global::Xunit.Assert.True(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval((-5))));
    }
}
