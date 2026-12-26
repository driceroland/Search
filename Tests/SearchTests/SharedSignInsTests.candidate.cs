// Generated from Tests/SearchTests/SharedSignInsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SharedSignInsTests
{
    [global::Xunit.Fact]
    public void testTheListIsPerProfileAndNormalised()
    {
        var one = Guid.NewGuid();
        var two = Guid.NewGuid();
        var oneKey = ("signins.sharedSites." + one.uuidString.lowercased)();
        var twoKey = ("signins.sharedSites." + two.uuidString.lowercased)();
        var oldOne = Store.settings.@object(forKey: oneKey);
        var oldTwo = Store.settings.@object(forKey: twoKey);
        try
        {
            Store.settings.removeObject(forKey: oneKey);
            Store.settings.removeObject(forKey: twoKey);
            SharedSignIns.setShared(true, site: "GitHub.com", profile: one);
            SharedSignIns.setShared(true, site: "google.com", profile: one);
            ((Action)(() => { var __swiftActual2 = SharedSignIns.sites(of: one); var __swiftExpected2 = new[] { "github.com", "google.com" }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
            global::Xunit.Assert.True(SharedSignIns.isShared("github.com", of: one));
            global::Xunit.Assert.False((SharedSignIns.isShared("github.com", of: two)), "a profile's list is its own");
            SharedSignIns.setShared(false, site: "github.com", profile: one);
            ((Action)(() => { var __swiftActual3 = SharedSignIns.sites(of: one); var __swiftExpected3 = new[] { "google.com" }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        }
        finally
        {
            if ((oldOne is { } __swiftOptional4))
            {
                Store.settings.set(__swiftOptional4, forKey: oneKey);
            }
            else
            {
                Store.settings.removeObject(forKey: oneKey);
            }
            if ((oldTwo is { } __swiftOptional5))
            {
                Store.settings.set(__swiftOptional5, forKey: twoKey);
            }
            else
            {
                Store.settings.removeObject(forKey: twoKey);
            }
        }
    }

    [global::Xunit.Fact]
    public void testTheSiteBehindAPage()
    {
        ((Action)(() => { var __swiftActual6 = SharedSignIns.site(of: new URL(@string: "https://www.github.com/pedro")); var __swiftExpected6 = "github.com"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = SharedSignIns.site(of: new URL(@string: "https://accounts.google.com/signin")); var __swiftExpected7 = "google.com"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = SharedSignIns.site(of: new URL(@string: "https://shop.example.co.uk/cart")); var __swiftExpected8 = "example.co.uk"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        global::Xunit.Assert.Null(SharedSignIns.site(of: new URL(@string: "search://settings")));
        global::Xunit.Assert.Null(SharedSignIns.site(of: new URL(@string: "file:///tmp/index.html")));
    }

    [global::Xunit.Fact]
    public async Task testANewSpaceIsSeededBeforeItsFirstPage()
    {
        var profile = Guid.NewGuid();
        var first = new Space(id: Guid.NewGuid(), name: "First", colour: 0, sharesSignIns: false, profile: profile);
        var second = new Space(id: Guid.NewGuid(), name: "Second", colour: 0, sharesSignIns: false, profile: profile);
        Spaces.known[first.id] = first;
        Spaces.known[second.id] = second;
        try
        {
            var canonical = Profiles.store(profile);
            var source = Spaces.store(@for: first.id);
            await source.httpCookieStore.setCookie(cookie("sid", value: "one", domain: "example.com"));
            SharedSignIns.share("example.com", from: source, profile: profile);
            await waitFor("the profile's store has the sign-in", (__swiftArg18_0) => await canonical.httpCookieStore.allCookies().contains((__swiftArg19_0) => (__swiftArg19_0.name == "sid")));
            var opened = Spaces.store(@for: second.id);
            var ready = expectation(description: "the new space's page may load");
            SharedSignIns.beforeLoad(@in: opened, () => ready.fulfill());
            await fulfillment(of: new[] { ready }, timeout: 10);
            var all = await opened.httpCookieStore.allCookies();
            global::Xunit.Assert.True((all.contains((__swiftArg21_0) => ((__swiftArg21_0.name == "sid") && (__swiftArg21_0.value == "one")))), "seeded from the profile's store before the page");
        }
        finally
        {
            SharedSignIns.forget(profile: profile);
            Spaces.known[first.id] = null;
            Spaces.known[second.id] = null;
            Store.settings.removeObject(forKey: ("signins.sharedSites." + profile.uuidString.lowercased)());
        }
    }

    [global::Xunit.Fact]
    public async Task testASignOutWhileASpaceWasClosedStaysASignOut()
    {
        var profile = Guid.NewGuid();
        var away = new Space(id: Guid.NewGuid(), name: "Away", colour: 0, sharesSignIns: false, profile: profile);
        Spaces.known[away.id] = away;
        try
        {
            var canonical = Profiles.store(profile);
            SharedSignIns.setShared(true, site: "example.com", profile: profile);
            var stale = Spaces.store(@for: away.id);
            await stale.httpCookieStore.setCookie(cookie("sid", value: "old", domain: "example.com"));
            await stale.httpCookieStore.setCookie(cookie("keep", value: "x", domain: "other.com"));
            var before = await canonical.httpCookieStore.allCookies();
            global::Xunit.Assert.False(before.contains((__swiftArg24_0) => (__swiftArg24_0.name == "sid")));
            var ready = expectation(description: "the space's page may load");
            SharedSignIns.beforeLoad(@in: stale, () => ready.fulfill());
            await fulfillment(of: new[] { ready }, timeout: 10);
            var all = await stale.httpCookieStore.allCookies();
            global::Xunit.Assert.False((all.contains((__swiftArg26_0) => (__swiftArg26_0.name == "sid"))), "the old sign-in doesn't come back");
            global::Xunit.Assert.True((all.contains((__swiftArg27_0) => (__swiftArg27_0.name == "keep"))), "another site's cookies are left alone");
        }
        finally
        {
            SharedSignIns.forget(profile: profile);
            Spaces.known[away.id] = null;
            Store.settings.removeObject(forKey: ("signins.sharedSites." + profile.uuidString.lowercased)());
        }
    }
}
