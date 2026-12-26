// Generated from Tests/SearchTests/SpaceRoutesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpaceRoutesTests
{
    [global::Xunit.Fact]
    public void testSiteOfAnAddressIsWebOnly()
    {
        ((Action)(() => { var __swiftActual7 = SpaceRoutes.site(of: url("https://www.figma.com/file/1")); var __swiftExpected7 = "figma.com"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        global::Xunit.Assert.Null(SpaceRoutes.site(of: url("mailto:me@figma.com")));
        global::Xunit.Assert.Null(SpaceRoutes.site(of: url("file:///tmp/a.html")));
        global::Xunit.Assert.Null(SpaceRoutes.site(of: url("search://settings")));
    }

    [global::Xunit.Fact]
    public void testSubdomainsMatchAndTheMostSpecificWins()
    {
        var routes = new[] { new SpaceRoute(site: "google.com", space: home.id), new SpaceRoute(site: "docs.google.com", space: work.id) };
        ((Action)(() => { var __swiftActual8 = SpaceRoutes.match(url("https://google.com/"), @in: routes)?.space; var __swiftExpected8 = home.id; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = SpaceRoutes.match(url("https://mail.google.com/x"), @in: routes)?.space; var __swiftExpected9 = home.id; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = SpaceRoutes.match(url("https://docs.google.com/d/1"), @in: routes)?.space; var __swiftExpected10 = work.id; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = SpaceRoutes.match(url("http://a.docs.google.com:8080/"), @in: routes)?.space; var __swiftExpected11 = work.id; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = SpaceRoutes.match(url("https://www.google.com/"), @in: routes)?.space; var __swiftExpected12 = home.id; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        global::Xunit.Assert.True((SpaceRoutes.match(url("https://notgoogle.com/"), @in: routes)) is null, "a suffix is not a subdomain");
        global::Xunit.Assert.Null(SpaceRoutes.match(url("https://google.com.evil.example/"), @in: routes));
        global::Xunit.Assert.Null(SpaceRoutes.match(url("ftp://google.com/"), @in: routes));
    }

    [global::Xunit.Fact]
    public void testLocalHostsMatchExactly()
    {
        var routes = new[] { new SpaceRoute(site: "localhost", space: work.id), new SpaceRoute(site: "127.0.0.1", space: home.id) };
        ((Action)(() => { var __swiftActual13 = SpaceRoutes.match(url("http://localhost:5173/"), @in: routes)?.space; var __swiftExpected13 = work.id; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        ((Action)(() => { var __swiftActual14 = SpaceRoutes.match(url("http://127.0.0.1:8000/"), @in: routes)?.space; var __swiftExpected14 = home.id; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        global::Xunit.Assert.Null(SpaceRoutes.match(url("http://[::1]:8000/"), @in: routes));
    }

    [global::Xunit.Fact]
    public void testOffSpacesOffAndGoneSpacesSendNothing()
    {
        var routes = new[] { new SpaceRoute(site: "figma.com", space: work.id), new SpaceRoute(site: "gone.example", space: Guid.NewGuid()) };
        var link = url("https://www.figma.com/file/1");
        ((Action)(() => { var __swiftActual15 = SpaceRoutes.space(@for: link, routes: routes, on: true, spaces: spaces); var __swiftExpected15 = work; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        global::Xunit.Assert.Null(SpaceRoutes.space(@for: link, routes: routes, on: false, spaces: spaces));
        global::Xunit.Assert.True((SpaceRoutes.space(@for: url("https://gone.example/"), routes: routes, on: true, spaces: spaces)) is null, "a rule whose space has gone is passed over");
        global::Xunit.Assert.Null(SpaceRoutes.space(@for: url("https://other.example/"), routes: routes, on: true, spaces: spaces));
    }
}
