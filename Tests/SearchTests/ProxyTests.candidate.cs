// Generated from Tests/SearchTests/ProxyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ProxyTests
{
    [global::Xunit.Fact]
    public void testATestRunKeepsThePasswordInMemoryAndLeavesTheKeychainAlone()
    {
        global::Xunit.Assert.True((Store.testing), "these tests run with SEARCH_PROBE set");
        ProxySecret.forget();
        ((Action)(() => { var __swiftActual1 = ProxySecret.read(); var __swiftExpected1 = ""; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ProxySecret.write("secret");
        ((Action)(() => { var __swiftActual2 = ProxySecret.read(); var __swiftExpected2 = "secret"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ProxySecret.forget();
        ((Action)(() => { var __swiftActual3 = ProxySecret.read(); var __swiftExpected3 = ""; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }
}
