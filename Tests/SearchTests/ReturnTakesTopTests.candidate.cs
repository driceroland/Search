// Generated from Tests/SearchTests/ReturnTakesTopTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ReturnTakesTopTests
{
    [global::Xunit.Fact]
    public void testAnAddressTypedOutGoesWhereItSays()
    {
        withBrowser(on: true, (browser) => { browser.typed = "wiki.example/teams"; global::Xunit.Assert.True((browser.picked) is null, "an address is not swapped for a row"); });
    }
}
