// Generated from Tests/SearchTests/DownloadLifecycleTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DownloadLifecycleTests
{
    private Browser browser;

    private LocalDownloadServer fixture;

    private Uri downloadFolder;

    private NSWindow window;

    private BrowserTab? page;

    [global::Xunit.Fact]
    public async Task testDeletedSpaceTakesItsRunningDownloadWithIt()
    {
        var tab = await openFixturePage();
        var entry = await startDownload("/cancel.bin", @in: tab);
        await waitUntil(() => ((entry.completedBytes >= (64 * 1024)) && (entry.destination != null)));
        var destination = (entry.destination ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var store = (entry.store ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var id = entry.id;
        browser.forgetDownloads(of: store);
        await waitUntil((__swiftArg6_0) => ((!browser.fetches.entries.contains)((__swiftArg7_0) => (__swiftArg7_0.id == id)) && browser.downloading.isEmpty));
        global::Xunit.Assert.True((entry.store) is null, "a forgotten store is still kept by its row");
        global::Xunit.Assert.False(FileManager.@default.fileExists(atPath: destination.path));
    }

    [global::Xunit.Fact]
    public async Task testCancelRemovesEntryAndPartialFile()
    {
        var tab = await openFixturePage();
        var entry = await startDownload("/cancel.bin", @in: tab);
        await waitUntil(() => ((entry.completedBytes >= (64 * 1024)) && (entry.destination != null)));
        var destination = (entry.destination ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var id = entry.id;
        browser.cancelDownload(entry);
        browser.cancelDownload(entry);
        await waitUntil((__swiftArg9_0) => ((!browser.fetches.entries.contains)((__swiftArg10_0) => (__swiftArg10_0.id == id)) && browser.downloading.isEmpty));
        global::Xunit.Assert.False(FileManager.@default.fileExists(atPath: destination.path));
        global::Xunit.Assert.True(browser.loot.kept.isEmpty);
    }

    [global::Xunit.Fact]
    public async Task testSavedPDFKeepsItsAddress()
    {
        var address = new URL(@string: "https://example.test/paper.pdf");
        var tab = await openFixturePage();
        browser.webView(tab.web, saveDataToFile: new Data("%PDF".utf8), suggestedFilename: "paper.pdf", mimeType: "application/pdf", originatingURL: address);
        ((Action)(() => { var __swiftActual19 = browser.loot.kept.first?.address; var __swiftExpected19 = address?.absoluteString; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
    }
}
