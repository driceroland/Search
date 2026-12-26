// Generated from Tests/SearchTests/DropTextTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DropTextTests
{
    [global::Xunit.Fact]
    public void testAnAddressOpensAsItself()
    {
        var browser = new Browser(@record: new WindowRecord());
        try
        {
            ((Action)(() => { var __swiftActual1 = browser.dropped("apple.com")?.absoluteString; var __swiftExpected1 = "https://apple.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            ((Action)(() => { var __swiftActual2 = browser.dropped(" https://example.org/a?b=1 ")?.absoluteString; var __swiftExpected2 = "https://example.org/a?b=1"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
            ((Action)(() => { var __swiftActual3 = browser.dropped("localhost:3000")?.absoluteString; var __swiftExpected3 = "http://localhost:3000"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        }
        finally
        {
            browser.closeAll();
        }
    }
}
