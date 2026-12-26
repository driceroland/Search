// Generated from Tests/SearchTests/ImportSidebarsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ImportSidebarsTests
{
    [global::Xunit.Fact]
    public void testDiasKeyIsDerivedAsDiaDerivesIt()
    {
        var root = Chromium.stretchedKey("search-test-secret");
        ((Action)(() => { var __swiftActual2 = new Data(root).map((__swiftArg1_0) => new String(format: "%02x", __swiftArg1_0)).joined(); var __swiftExpected2 = "d61adb8cd8f7eed84c98a8af0b0d6849"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual4 = DiaTabs.key(root: root, profile: "Default").map((__swiftArg3_0) => new String(format: "%02x", __swiftArg3_0)).joined(); var __swiftExpected4 = "dece82845ecdfca52e785ce3ea956c43b7decc959e11ac9ad53e53d0c6c022f2"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testDiasSidebarDecryptsAndReadsWithItsSpacesFavouritesPinsAndFolders()
    {
        checkDia(wal: false);
    }

    [global::Xunit.Fact]
    public void testDiasSidebarInWALModeReads()
    {
        checkDia(wal: true);
    }
}
