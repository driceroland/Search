// Generated from Tests/SearchTests/ManualBookmarkTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ManualBookmarkTests
{
    [global::Xunit.Fact]
    public void testSavesTheTypedAddressAndName()
    {
        string @file = "manual-bookmark-create.json";
        var bookmarks = new Bookmarks(@file: @file);
        string original = "http://example.com/go?next=%2Fkeep#section";
        var saved = (bookmarks.add(address: $" {(original)}\n", title: " Original address ") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = saved.title; var __swiftExpected1 = "Original address"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = saved.url; var __swiftExpected2 = original; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        Disk.drain();
        ((Action)(() => { var __swiftActual3 = new Bookmarks(@file: @file).roots; var __swiftExpected3 = new[] { saved }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testInvalidAddressesAreNotSaved()
    {
        var bookmarks = new Bookmarks(@file: "manual-bookmark-invalid.json");
        foreach (var address in new[] { "", "two words", "https://", "http:///missing-host", "javascript:void(0)" })
        {
            global::Xunit.Assert.True((bookmarks.add(address: address, title: "Example")) is null, address);
        }
        global::Xunit.Assert.True(bookmarks.isEmpty);
    }
}
