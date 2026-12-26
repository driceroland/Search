// Generated from Tests/SearchTests/SplitManyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SplitManyTests
{
    [global::Xunit.Fact]
    public void testTheRowWritesEveryPageOfTheSplit()
    {
        withBrowser((browser, t) => { browser.pair(t[2], with: t[1], onLeft: false); browser.pair(t[3], with: t[2], onLeft: false); var row = (browser.allRows()[browser.spaceID.uuidString] ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); ((Action)(() => { var __swiftActual8 = row.splits.count; var __swiftExpected8 = 1; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))(); ((Action)(() => { var __swiftActual9 = row.splits.first?.tabs; var __swiftExpected9 = new[] { 1, 2, 3 }; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))(); ((Action)(() => { var __swiftActual10 = row.splits.first?.sizes.count; var __swiftExpected10 = 3; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))(); });
    }
}
