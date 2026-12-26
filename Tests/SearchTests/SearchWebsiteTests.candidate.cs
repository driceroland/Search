// Generated from Tests/SearchTests/SearchWebsiteTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SearchWebsiteTests
{
    [global::Xunit.Fact]
    public void testWebsiteIsSearchsOwnSiteOverHTTPS()
    {
        ((Action)(() => { var __swiftActual1 = Links.website.scheme; var __swiftExpected1 = "https"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Links.website.host(); var __swiftExpected2 = "searchbrowser.app"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.True((Links.website.path.isEmpty || (Links.website.path == "/")));
    }
}
