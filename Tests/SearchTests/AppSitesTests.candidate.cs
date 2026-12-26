// Generated from Tests/SearchTests/AppSitesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AppSitesTests
{
    private Browser browser;

    [global::Xunit.Fact]
    public void testTheSiteIsTheRegistrableDomain()
    {
        ((Action)(() => { var __swiftActual1 = BlockedPopups.site(of: new URL(@string: "https://us02web.zoom.us/j/123")); var __swiftExpected1 = "zoom.us"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testTheBoxSaysForHowLong()
    {
        ((Action)(() => { var __swiftActual2 = AppSites.offer(site: "zoom.us", app: "zoom.us", shy: false); var __swiftExpected2 = "Always allow zoom.us to open zoom.us"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = AppSites.offer(site: "zoom.us", app: "zoom.us", shy: true); var __swiftExpected3 = "Allow zoom.us to open zoom.us in this tab"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testAStoredListThatIsNotAListReadsAsEmpty()
    {
        Store.settings.set("zoom.us", forKey: "privacy.appSites");
        global::Xunit.Assert.True(new Preferences().appSites.isEmpty);
        Store.settings.removeObject(forKey: "privacy.appSites");
    }

    [global::Xunit.Fact]
    public void testOnlyThePageOrAFrameOfItsOwnSiteOnHttpsHasASite()
    {
        var top = new URL(@string: "https://us02web.zoom.us/j/123");
        ((Action)(() => { var __swiftActual4 = AppSites.site(top: top, frameScheme: "https", frameHost: "us02web.zoom.us"); var __swiftExpected4 = "zoom.us"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = AppSites.site(top: top, frameScheme: "https", frameHost: "zoom.us"); var __swiftExpected5 = "zoom.us"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        global::Xunit.Assert.Null(AppSites.site(top: top, frameScheme: "https", frameHost: "ads.example.com"));
        global::Xunit.Assert.Null(AppSites.site(top: top, frameScheme: "", frameHost: ""));
        global::Xunit.Assert.Null(AppSites.site(top: top, frameScheme: null, frameHost: null));
        global::Xunit.Assert.Null(AppSites.site(top: new URL(@string: "http://zoom.us/j/1"), frameScheme: "http", frameHost: "zoom.us"));
        global::Xunit.Assert.Null(AppSites.site(top: top, frameScheme: "http", frameHost: "zoom.us"));
        ((Action)(() => { var __swiftActual6 = AppSites.site(top: new URL(@string: "http://127.0.0.1:8080/own"), frameScheme: "http", frameHost: "127.0.0.1"); var __swiftExpected6 = "127.0.0.1"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.Null(AppSites.site(top: new URL(@string: "http://127.0.0.1:8080/own"), frameScheme: "http", frameHost: "localhost"));
        global::Xunit.Assert.Null(AppSites.site(top: top, frameScheme: "https", frameHost: "evil.example"));
        global::Xunit.Assert.Null(AppSites.site(top: null, frameScheme: "https", frameHost: "zoom.us"));
    }

    [global::Xunit.Fact]
    public void testAPrivatePageWithNoTabKeepsNothing()
    {
        browser.allowApp("us.zoom.xos", site: "zoom.us", @in: null, shy: true);
        global::Xunit.Assert.True(browser.prefs.appSites.isEmpty);
        global::Xunit.Assert.True(new Preferences().appSites.isEmpty);
    }
}
