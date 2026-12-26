// Generated from Tests/SearchTests/ShutHushTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ShutHushTests
{
    private Browser browser;

    [global::Xunit.Fact]
    public void testAVideoFloatedOutPlaysOn()
    {
        var floated = page("https://example.com/video");
        floated.noisy = true;
        floated.floating = true;
        browser.shut = true;
        global::Xunit.Assert.True(browser.hushShut().isEmpty);
    }
}
