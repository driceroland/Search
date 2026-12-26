// Generated from Tests/SearchTests/HTTPAuthPageHostTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HTTPAuthPageHostTests
{
    [global::Xunit.Fact]
    public void testOnlyThePagesOwnServerIsFilledOrRemembered()
    {
        global::Xunit.Assert.True(HTTPAuthentication.forPage("intranet.example", asking: "intranet.example"));
        global::Xunit.Assert.True(HTTPAuthentication.forPage("Intranet.Example", asking: "intranet.example"));
        global::Xunit.Assert.False((HTTPAuthentication.forPage("news.example", asking: "intranet.example")), "a picture or frame from another server");
        global::Xunit.Assert.False(HTTPAuthentication.forPage("example", asking: "intranet.example"));
        global::Xunit.Assert.False((HTTPAuthentication.forPage(null, asking: "intranet.example")), "a tab with no page yet");
        global::Xunit.Assert.False(HTTPAuthentication.forPage("", asking: ""));
    }
}
