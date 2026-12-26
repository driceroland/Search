// Generated from Tests/SearchTests/SpacesExportTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpacesExportTests
{
    [global::Xunit.Fact]
    public void testNamesAndAddressesAreEscaped()
    {
        var html = SpacesExport.html(sample());
        global::Xunit.Assert.True(html.contains("<H3>Work &amp; &lt;Play&gt;</H3>"));
        global::Xunit.Assert.True(html.contains("HREF=\"https://example.com/top?a=1&amp;b=2\""));
        global::Xunit.Assert.True(html.contains("Top row &quot;quoted&quot;"));
        global::Xunit.Assert.False(html.contains("<Play>"));
    }

    [global::Xunit.Fact]
    public void testTheSpacesFileReadsBackAsItWasWritten()
    {
        var bundle = sample();
        var read = (SpacesExport.bundle(SpacesExport.json(bundle)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual2 = read.profiles; var __swiftExpected2 = bundle.profiles; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.Null(SpacesExport.bundle(new Data("{\"history\": []}".utf8)));
        global::Xunit.Assert.Null(SpacesExport.bundle(new Data("{\"format\": \"other\", \"version\": 1, \"exported\": \"2026-01-01T00:00:00Z\", \"profiles\": []}".utf8)));
    }
}
