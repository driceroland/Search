// Generated from Tests/SearchTests/FormRelayOriginTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FormRelayOriginTests
{
    private bool same(string scheme, string host, long port, string page)
    {
        return FormRelay.sameOrigin(scheme: scheme, host: host, port: port, @as: new URL(@string: page));
    }

    [global::Xunit.Fact]
    public void testTheSameOriginIsHeard()
    {
        global::Xunit.Assert.True(same("https", "example.com", 0, "https://example.com/login"));
        global::Xunit.Assert.True(same("https", "Example.COM", 443, "https://example.com:443/"));
        global::Xunit.Assert.True(same("http", "127.0.0.1", 8843, "http://127.0.0.1:8843/victim"));
        global::Xunit.Assert.True(same("http", "::1", 8080, "http://[::1]:8080/"));
    }

    [global::Xunit.Fact]
    public void testAnotherOriginIsNot()
    {
        global::Xunit.Assert.False(same("http", "localhost", 8843, "http://127.0.0.1:8843/victim"));
        global::Xunit.Assert.False(same("http", "example.com", 0, "https://example.com/"));
        global::Xunit.Assert.False(same("https", "evil.example.com", 0, "https://example.com/"));
        global::Xunit.Assert.False(same("https", "example.com", 8443, "https://example.com/"));
        global::Xunit.Assert.False(same("https", "example.com", 0, "https://example.com:8443/"));
        global::Xunit.Assert.False(same("", "", 0, "https://example.com/"));
        global::Xunit.Assert.False(FormRelay.sameOrigin(scheme: "https", host: "example.com", port: 0, @as: null));
        global::Xunit.Assert.False(same("about", "", 0, "about:blank"));
    }
}
