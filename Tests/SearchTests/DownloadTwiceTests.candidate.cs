// Generated from Tests/SearchTests/DownloadTwiceTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DownloadTwiceTests
{
    private FetchEntry going(Uri? url, Guid? profile = null)
    {
        var entry = new FetchEntry(name: "report.pdf", request: url.map((__swiftArg1_0) => new URLRequest(url: __swiftArg1_0)), webView: null);
        entry.profile = (profile ?? me);
        return entry;
    }

    private Keep kept(string? address, string path = "/Downloads/report.pdf")
    {
        return new Keep(name: "report.pdf", from: "files.example", path: path, date: DateTimeOffset.UtcNow, address: address);
    }

    [global::Xunit.Fact]
    public void testTheDownloadAskingIsNeverItsOwnTwin()
    {
        var asking = going(url);
        global::Xunit.Assert.Null(twice(entries: new[] { asking }, besides: asking));
    }

    [global::Xunit.Fact]
    public void testAnotherProfilesDownloadIsNotATwin()
    {
        global::Xunit.Assert.Null(twice(entries: new[] { going(url, profile: Guid.NewGuid()) }));
    }

    [global::Xunit.Fact]
    public void testOneWhoseAddressWentWithTheHistoryIsNotMatched()
    {
        var first = going(url);
        first.addressForgotten = true;
        global::Xunit.Assert.Null(twice(entries: new[] { first }));
    }

    [global::Xunit.Fact]
    public void testAFileGoneFromWhereItWasSavedIsNotAsked()
    {
        global::Xunit.Assert.Null(twice(kept: new[] { kept(url.absoluteString) }, exists: false));
    }

    [global::Xunit.Fact]
    public void testAKeptFileWithNoAddressIsNotMatched()
    {
        global::Xunit.Assert.Null(twice(kept: new[] { kept(null) }));
    }

    [global::Xunit.Fact]
    public void testTheWarningIsOnUntilTurnedOff()
    {
        TestWorld.enter();
        var store = Store.settings;
        var saved = store.@object(forKey: "downloads.twice");
        try
        {
            store.removeObject(forKey: "downloads.twice");
            global::Xunit.Assert.True((new Preferences().warnsDownloadingTwice), "on for everyone who never touched it");
            store.set(false, forKey: "downloads.twice");
            global::Xunit.Assert.False((new Preferences().warnsDownloadingTwice), "and off once turned off");
        }
        finally
        {
            store.set(saved, forKey: "downloads.twice");
        }
    }
}
