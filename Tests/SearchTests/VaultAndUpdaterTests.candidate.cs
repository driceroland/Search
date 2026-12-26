// Generated from Tests/SearchTests/VaultAndUpdaterTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class VaultAndUpdaterTests
{
    [global::Xunit.Fact]
    public void testHostIsTheSiteWithoutWWW()
    {
        ((Action)(() => { var __swiftActual1 = Vault.host(of: "https://www.example.com/login?next=/"); var __swiftExpected1 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Vault.host(of: "  Example.COM  "); var __swiftExpected2 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Vault.host(of: "http://accounts.example.com"); var __swiftExpected3 = "accounts.example.com"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testHostIsEmptyForAnythingButAWebsite()
    {
        ((Action)(() => { var __swiftActual4 = Vault.host(of: "android://hash@com.vendor.app/"); var __swiftExpected4 = ""; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = Vault.host(of: "ftp://example.com"); var __swiftExpected5 = ""; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = Vault.host(of: ""); var __swiftExpected6 = ""; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    private readonly HashSet<string> suffixes = new[] { "com", "uk", "co.uk", "github.io" };

    private string domain(string host)
    {
        return Registrable.domain(of: host, isSuffix: (__swiftArg7_0) => this.suffixes.contains(__swiftArg7_0));
    }

    [global::Xunit.Fact]
    public void testRegistrableDomainIsTheSiteAboveASuffix()
    {
        ((Action)(() => { var __swiftActual8 = domain("accounts.example.com"); var __swiftExpected8 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = domain("www.bbc.co.uk"); var __swiftExpected9 = "bbc.co.uk"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = domain("bbc.co.uk"); var __swiftExpected10 = "bbc.co.uk"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testRegistrableDomainLeavesAddressesWhole()
    {
        ((Action)(() => { var __swiftActual12 = domain("192.168.1.10"); var __swiftExpected12 = "192.168.1.10"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = domain("[::1]"); var __swiftExpected13 = "[::1]"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
    }

    [global::Xunit.Fact]
    public void testRegistrableDomainWithoutASuffixListIsTheHost()
    {
        ((Action)(() => { var __swiftActual14 = Registrable.domain(of: "accounts.example.com", isSuffix: null); var __swiftExpected14 = "accounts.example.com"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
    }

    [global::Xunit.Fact]
    public void testExportWithoutAPasswordColumnIsSkippedWhole()
    {
        var result = Vault.take(csv: "url,username\nhttps://example.com,me\nhttps://example.org,you\n");
        ((Action)(() => { var __swiftActual15 = result.kept; var __swiftExpected15 = 0; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        ((Action)(() => { var __swiftActual16 = result.skipped; var __swiftExpected16 = 2; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
    }

    [global::Xunit.Fact]
    public void testEmptyExportKeepsAndSkipsNothing()
    {
        var result = Vault.take(csv: "");
        ((Action)(() => { var __swiftActual17 = result.kept; var __swiftExpected17 = 0; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        ((Action)(() => { var __swiftActual18 = result.skipped; var __swiftExpected18 = 0; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
    }

    [global::Xunit.Fact]
    public void testRowsThatCannotBeKeptAreCountedAsSkipped()
    {
        string csv = "name,url,username,password,note\nno password,https://example.com,me,,\nno site,,me,secret,\nan app,android://hash@com.vendor.app/,me,secret,\ntoo short,https://example.com";
        var result = Vault.take(csv: csv);
        ((Action)(() => { var __swiftActual19 = result.kept; var __swiftExpected19 = 0; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
        ((Action)(() => { var __swiftActual20 = result.skipped; var __swiftExpected20 = 4; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
    }

    [global::Xunit.Fact]
    public void testQuotedFieldsWithNewlinesAndQuotesStayOneRow()
    {
        string csv = "url,username,password\nandroid://hash@com.vendor.app/,\"a \"\"quoted\"\"\nname\",secret\n";
        var result = Vault.take(csv: csv);
        ((Action)(() => { var __swiftActual21 = result.kept; var __swiftExpected21 = 0; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
        ((Action)(() => { var __swiftActual22 = result.skipped; var __swiftExpected22 = 1; global::Xunit.Assert.Equal(__swiftExpected22, __swiftActual22); }))();
    }

    [global::Xunit.Fact]
    public void testWindowsLineEndingsAndBlankLinesDoNotAddRows()
    {
        string csv = "url,username,password\r\nandroid://x@com.app/,me,secret\r\n\r\n";
        ((Action)(() => { var __swiftActual23 = Vault.take(csv: csv).skipped; var __swiftExpected23 = 1; global::Xunit.Assert.Equal(__swiftExpected23, __swiftActual23); }))();
    }

    [global::Xunit.Fact]
    public void testReleaseWithoutAMinimumRunsHere()
    {
        global::Xunit.Assert.True(release(minimum: null).runsHere);
    }

    [global::Xunit.Fact]
    public void testReleaseNeedingANewerMacIsNotOffered()
    {
        global::Xunit.Assert.False(release(minimum: "99").runsHere);
        global::Xunit.Assert.False(release(minimum: "99.1.2").runsHere);
    }

    [global::Xunit.Fact]
    public void testReleaseNeedingAnOlderMacRunsHere()
    {
        global::Xunit.Assert.True(release(minimum: "10.15").runsHere);
        global::Xunit.Assert.True(release(minimum: "14").runsHere);
    }

    [global::Xunit.Fact]
    public void testAnUnreadableMinimumCountsAsZero()
    {
        global::Xunit.Assert.True(release(minimum: "soon").runsHere);
    }

    [global::Xunit.Fact]
    public void testGarbageIsNotAFeed()
    {
        global::Xunit.Assert.Null(Updater.opened(new Data("not a zip".utf8)));
        global::Xunit.Assert.Null(Updater.opened(new Data()));
    }
}
