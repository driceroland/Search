// Generated from Tests/SearchTests/WebKitImportTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WebKitImportTests
{
    private Uri orion
    {
        get
        {
            return Chromium.@base.appendingPathComponent("Orion", isDirectory: true);
        }
    }

    private Uri safari
    {
        get
        {
            return Chromium.@base.appendingPathComponent("Safari", isDirectory: true);
        }
    }

    [global::Xunit.Fact]
    public void testOrionWrittenDates()
    {
        global::Xunit.Assert.NotNull(WebKitBrowser.written("2026-11-01T10:00:00Z"));
        global::Xunit.Assert.NotNull(WebKitBrowser.written("2026-11-01 10:00:00"));
        ((Action)(() => { var __swiftActual1 = WebKitBrowser.written("0.0"); var __swiftExpected1 = null; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.Null(WebKitBrowser.written("yesterday"));
    }
}
