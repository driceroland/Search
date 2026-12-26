// Generated from Tests/SearchTests/ClearHistorySpanTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ClearHistorySpanTests
{
    private List<Browser> browsers = new List<Browser> {  };

    [global::Xunit.Fact]
    public void testPartialClearForgetsOnlyRecentDownloadAddresses()
    {
        var loot = Loot.of(Profile.personalID);
        loot.forgetAll();
        try
        {
            var now = DateTimeOffset.UtcNow;
            loot.add(new Keep(name: "old.zip", from: "old.example", path: "/tmp/span-old.zip", date: now.addingTimeInterval((-(3 * 3600))), address: "https://old.example/old.zip"));
            loot.add(new Keep(name: "new.zip", from: "new.example", path: "/tmp/span-new.zip", date: now.addingTimeInterval((-600)), address: "https://new.example/new.zip"));
            loot.forgetAddresses(since: now.addingTimeInterval((-3600)));
            var by = new Dictionary(uniqueKeysWithValues: loot.kept.map((__swiftArg1_0) => (__swiftArg1_0.name, __swiftArg1_0.address)));
            ((Action)(() => { var __swiftActual2 = (by["old.zip"] ?? null); var __swiftExpected2 = "https://old.example/old.zip"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
            global::Xunit.Assert.Null((by["new.zip"] ?? null));
            loot.forgetAddresses();
            global::Xunit.Assert.True(loot.kept.allSatisfy((__swiftArg3_0) => (__swiftArg3_0.address == null)));
        }
        finally
        {
            loot.forgetAll();
        }
    }
}
