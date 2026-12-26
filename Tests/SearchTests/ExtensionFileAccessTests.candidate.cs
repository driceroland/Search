// Generated from Tests/SearchTests/ExtensionFileAccessTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionFileAccessTests
{
    [global::Xunit.Fact]
    public void testOnlyFilePatternsReachFiles()
    {
        global::Xunit.Assert.True(Extensions.reachesFiles(new WKWebExtension.MatchPattern(@string: "file:///*")));
        global::Xunit.Assert.True(Extensions.withheld(new WKWebExtension.MatchPattern(@string: "file://*/*")));
        global::Xunit.Assert.False(Extensions.withheld(new WKWebExtension.MatchPattern(@string: "https://*/*")));
        global::Xunit.Assert.False(Extensions.withheld(WKWebExtension.MatchPattern.allURLs()));
    }
}
