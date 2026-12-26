// Generated from Tests/SearchTests/FetchEntryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FetchEntryTests
{
    [global::Xunit.Fact]
    public void testCopyAddressOffersOnlyWhatAnotherAppCanFetch()
    {
        string? address(string text)
        {
            return Keep.address(of: new URL(@string: text));
        }
        string signed = "https://cdn.example.test/a%20b.zip?x-amz-signature=a%2Fb+c&y=1#part";
        ((Action)(() => { var __swiftActual1 = address(signed); var __swiftExpected1 = signed; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = address("http://example.test/a.zip"); var __swiftExpected2 = "http://example.test/a.zip"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = address("https://me:made-up@example.test/a.zip"); var __swiftExpected3 = "https://example.test/a.zip"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.Null(address("blob:https://example.test/1234"));
        global::Xunit.Assert.Null(address("data:text/plain,hello"));
        global::Xunit.Assert.Null(address("file:///tmp/a.zip"));
        global::Xunit.Assert.Null(Keep.address(of: null));
        global::Xunit.Assert.Null(new FetchEntry(name: "a.zip", request: null, webView: null).address);
    }

    [global::Xunit.Fact]
    public void testAnAddressSurvivesTheListsFile()
    {
        var keep = new Keep(name: "a.zip", from: "example.test", path: "/tmp/a.zip", date: new Date(timeIntervalSince1970: 0), address: "https://example.test/a.zip");
        var read = new JSONDecoder().decode(Keep.self, from: new JSONEncoder().encode(keep));
        ((Action)(() => { var __swiftActual4 = read; var __swiftExpected4 = keep; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testDownloadSpeedUsesRecentBytesEvenWhenSizeIsUnknown()
    {
        var entry = new FetchEntry(name: "archive.zip", request: null, webView: null);
        try
        {
            var progress = new Progress(totalUnitCount: (-1));
            void @record(long bytes, TimeInterval at)
            {
                progress.completedUnitCount = bytes;
                entry.@record(progress, trackFile: false, at: at);
            }
            @record(1_000_000, at: 1);
            @record(1_010_000, at: 1.1);
            global::Xunit.Assert.Null(entry.speedLabel);
            @record(1_100_000, at: 1.5);
            ((Action)(() => { var __swiftActual5 = entry.speedLabel; var __swiftExpected5 = "200 KB/s"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
            @record(3_100_000, at: 2.5);
            ((Action)(() => { var __swiftActual6 = entry.speedLabel; var __swiftExpected6 = "2 MB/s"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
            @record(100, at: 3);
            global::Xunit.Assert.True((entry.speedLabel) is null, "a restarted byte counter begins a new sample");
            @record(1_100, at: 4);
            ((Action)(() => { var __swiftActual7 = entry.speedLabel; var __swiftExpected7 = "1 KB/s"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
            progress.totalUnitCount = 1_100;
            @record(1_100, at: 5);
            global::Xunit.Assert.Null(entry.speedLabel);
        }
        finally
        {
            entry.clear();
        }
    }

    [global::Xunit.Fact]
    public async Task testBeginResumeRejectsDuplicateActionWhileWebKitStarts()
    {
        var webView = makeWebView();
        var entry = new FetchEntry(name: "archive.zip", request: null, webView: webView);
        entry.failed(new NSError(domain: "DownloadFixture", code: 1), resumeData: new Data(new[] { 1 }));
        var fetches = new Fetches();
        var first = (fetches.beginResume(entry) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True(fetches.accepts(first));
        global::Xunit.Assert.Null(fetches.beginResume(entry));
    }
}
