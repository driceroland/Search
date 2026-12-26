// Generated from Tests/SearchTests/CustomFiltersTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CustomFiltersTests
{
    [global::Xunit.Fact]
    public void testOnlyAcceptsHTTPSSubscriptionURLs()
    {
        ((Action)(() => { var __swiftActual1 = CustomFilters.subscriptionURL(" HTTPS://EXAMPLE.COM:443/a?b=1#part ")?.absoluteString; var __swiftExpected1 = "https://example.com/a?b=1"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        foreach (var value in new[] { "http://example.com/", "file:///filters", "https:///file", "https://name:pass@example.com/", "example.com" })
        {
            global::Xunit.Assert.True((CustomFilters.subscriptionURL(value)) is null, value);
        }
    }
}
