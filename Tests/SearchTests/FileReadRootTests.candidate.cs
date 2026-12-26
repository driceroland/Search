// Generated from Tests/SearchTests/FileReadRootTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FileReadRootTests
{
    private Uri home;

    [global::Xunit.Fact]
    public void testTwoFoldersUpWithinAFolderOfHome()
    {
        var folder = home.appendingPathComponent("Docs/site/a/b");
        ((Action)(() => { var __swiftActual1 = WKWebView.readRoot(folder, home: home).path; var __swiftExpected1 = home.appendingPathComponent("Docs/site").path; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testNeverAFolderDirectlyInHome()
    {
        var folder = home.appendingPathComponent("Docs/site/a");
        ((Action)(() => { var __swiftActual2 = WKWebView.readRoot(folder, home: home).path; var __swiftExpected2 = home.appendingPathComponent("Docs/site").path; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testALinkToHomeIsHome()
    {
        var folder = home.appendingPathComponent("Docs/link/Docs/site/a");
        ((Action)(() => { var __swiftActual3 = WKWebView.readRoot(folder, home: home).path; var __swiftExpected3 = home.appendingPathComponent("Docs/link/Docs/site").path; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testSameItemFollowsLinks()
    {
        global::Xunit.Assert.True(WKWebView.sameItem(home.appendingPathComponent("Docs/link"), home));
        global::Xunit.Assert.False(WKWebView.sameItem(home.appendingPathComponent("Docs"), home));
        global::Xunit.Assert.False(WKWebView.sameItem(home.appendingPathComponent("missing"), home));
    }

    [global::Xunit.Fact]
    public void testTheDataVolumeIsAVolume()
    {
        global::Xunit.Assert.True(WKWebView.isVolume(new URL(fileURLWithPath: "/")));
        global::Xunit.Assert.False(WKWebView.isVolume(home));
    }

    [global::Xunit.Fact]
    public void testSpellingKeepsQueryAndFragment()
    {
        var page = (new URL(@string: "file:///private/tmp/site/index.html?tab=2#top") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var moved = WKWebView.spelledLike(new URL(fileURLWithPath: "/tmp/site"), page);
        ((Action)(() => { var __swiftActual4 = moved.absoluteString; var __swiftExpected4 = "file:///tmp/site/index.html?tab=2#top"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
