// Generated from Tests/SearchTests/KeywordAddressTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class KeywordAddressTests
{
    [global::Xunit.Fact]
    public void testAnAddressWithASchemeIsLeftAsItIs()
    {
        ((Action)(() => { var __swiftActual2 = Keyword.address(" http://example.com/?q=%s "); var __swiftExpected2 = "http://example.com/?q=%s"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Keyword.address(""); var __swiftExpected3 = ""; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }
}
