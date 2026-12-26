// Generated from Tests/SearchTests/PinToSiteTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinToSiteTests
{
    [global::Xunit.Fact]
    public void testAHostTheListDoesntNameKeepsTheRule()
    {
        global::Xunit.Assert.Null(pin("^https?://example\\.com/.*\\.user\\.js", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://notgreasyfork\\.org/.*\\.user\\.js", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://(([^\\.]+).github\\.io)/(.*)\\.user\\.js", new[] { "github.io" }));
        global::Xunit.Assert.Null(pin("^https?://.*\\.greasyfork\\.org/x", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://greasyfork\\.org:[0-9]+/x", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://greasyfork.?org/x", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://greasyfork.org/x|https?://bank\\.com/", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://greasyfork.org/[]|https?://bank\\.com/", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://greasyfork.org/?evil\\.com/", new[] { "greasyfork.org" }));
        global::Xunit.Assert.Null(pin("^https?://greasyfork.org/*evil\\.com/", new[] { "greasyfork.org" }));
        global::Xunit.Assert.True((pin("^https?://greasyfork.org/(?:a|b)\\.user\\.js(?:$|\\?|\\#)", new[] { "greasyfork.org" })) is not null, "inside a group is fine");
    }
}
