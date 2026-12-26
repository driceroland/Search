// Generated from Tests/SearchTests/GeckoTabsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GeckoTabsTests
{
    private Uri scratch;

    [global::Xunit.Fact]
    public void testZenTabsKeepTheirSpaceFromZensOwnFile()
    {
        var profile = scratch.appendingPathComponent("zen", isDirectory: true);
        FileManager.@default.createDirectory(at: profile, withIntermediateDirectories: true);
        ZenImportTests.mozlz4(json: ZenImportTests.sidebarFixture()).write(to: profile.appendingPathComponent("zen-sessions.jsonlz4"));
        var snapshot = Zen.sessionTabs(inProfile: profile);
        var open = (snapshot.windows.first?.first ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = open.url.absoluteString; var __swiftExpected1 = "https://open.example/"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual3 = open.space.flatMap((__swiftArg2_0) => snapshot.spaceNames[__swiftArg2_0]); var __swiftExpected3 = "Work"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }
}
