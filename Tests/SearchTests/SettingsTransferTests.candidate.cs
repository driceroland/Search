// Generated from Tests/SearchTests/SettingsTransferTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SettingsTransferTests
{
    [global::Xunit.Fact]
    public void testSettingsFileRoundTrip()
    {
        var @file = makeFolder().appendingPathComponent("Search Settings.json");
        var sent = new SettingsTransfer(look: "dark", sidebar: false, showsGroupColourBelowTabs: true, newTabPosition: "next", groupsCommandLinks: true, blocksAdsAndTrackers: true, usesCustomFilters: true, customFilters: "example.com##.ad", filterSubscriptions: new[] { "https://example.com/filter.txt" });
        sent.write(to: @file);
        ((Action)(() => { var __swiftActual1 = SettingsTransfer.read(@file); var __swiftExpected1 = sent; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }

    [global::Xunit.Fact]
    public void testOtherJSONAndLinksAreNotSettingsFiles()
    {
        var folder = makeFolder();
        var original = folder.appendingPathComponent("settings.json");
        new SettingsTransfer().write(to: original);
        var link = folder.appendingPathComponent("link.json");
        FileManager.@default.createSymbolicLink(at: link, withDestinationURL: original);
        global::Xunit.Assert.Null(SettingsTransfer.read(link));
        new Data("{\"metadata\":{\"data_type\":\"history\"},\"history\":[]}".utf8).write(to: original);
        global::Xunit.Assert.Null(SettingsTransfer.read(original));
    }

    [global::Xunit.Fact]
    public void testOtherDefaultsAreIgnored()
    {
        var @file = makeFolder().appendingPathComponent("settings.json");
        string json = "{\n  \"format\": \"search-settings\",\n  \"version\": 1,\n  \"look\": \"dark\",\n  \"bench\": true,\n  \"downloads.ask\": false,\n  \"search.custom\": \"https://example.com/?q=%s\"\n}";
        new Data(json.utf8).write(to: @file);
        ((Action)(() => { var __swiftActual2 = SettingsTransfer.read(@file); var __swiftExpected2 = new SettingsTransfer(look: "dark"); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
