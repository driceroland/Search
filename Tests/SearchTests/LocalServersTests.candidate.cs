// Generated from Tests/SearchTests/LocalServersTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LocalServersTests
{
    [global::Xunit.Fact]
    public void testOnlyThePagesOwnRequests()
    {
        global::Xunit.Assert.True(LocalServers.own(origin: "https://studio.example.com", page: studio));
        foreach (var origin in new[] { "https://ads.example.net", "http://studio.example.com", "https://studio.example.com:8443", "null", "" })
        {
            global::Xunit.Assert.False((LocalServers.own(origin: origin, page: studio)), origin);
        }
        global::Xunit.Assert.False(LocalServers.own(origin: null, page: studio));
        global::Xunit.Assert.False(LocalServers.own(origin: "https://studio.example.com", page: null));
    }
}
