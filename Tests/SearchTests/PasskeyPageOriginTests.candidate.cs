// Generated from Tests/SearchTests/PasskeyPageOriginTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PasskeyPageOriginTests
{
    private Uri? page(string text)
    {
        return new URL(@string: text);
    }

    [global::Xunit.Fact]
    public void testThePagesOwnOrigin()
    {
        global::Xunit.Assert.True(Passkeys.isPage(scheme: "https", host: "example.com", port: 0, of: page("https://example.com/login")));
        global::Xunit.Assert.True(Passkeys.isPage(scheme: "https", host: "Example.COM", port: 0, of: page("https://example.com/")));
        global::Xunit.Assert.True(Passkeys.isPage(scheme: "http", host: "localhost", port: 3000, of: page("http://localhost:3000/")));
    }

    [global::Xunit.Fact]
    public void testThePortLeftOutIsTheSchemesOwn()
    {
        global::Xunit.Assert.True(Passkeys.isPage(scheme: "https", host: "example.com", port: 443, of: page("https://example.com/")));
        global::Xunit.Assert.True(Passkeys.isPage(scheme: "https", host: "example.com", port: 0, of: page("https://example.com:443/")));
        global::Xunit.Assert.False(Passkeys.isPage(scheme: "https", host: "example.com", port: 8443, of: page("https://example.com/")));
    }

    [global::Xunit.Fact]
    public void testAnotherOriginIsNot()
    {
        global::Xunit.Assert.False(Passkeys.isPage(scheme: "https", host: "bank.example", port: 0, of: page("https://example.com/")));
        global::Xunit.Assert.False(Passkeys.isPage(scheme: "https", host: "login.example.com", port: 0, of: page("https://example.com/")));
        global::Xunit.Assert.False(Passkeys.isPage(scheme: "http", host: "localhost", port: 0, of: page("https://localhost/")));
    }

    [global::Xunit.Fact]
    public void testAnAddressLiteral()
    {
        global::Xunit.Assert.True(Passkeys.isPage(scheme: "http", host: "::1", port: 8080, of: page("http://[::1]:8080/")));
    }

    [global::Xunit.Fact]
    public void testNoPageOrNoHostIsNot()
    {
        global::Xunit.Assert.False(Passkeys.isPage(scheme: "https", host: "example.com", port: 0, of: null));
        global::Xunit.Assert.False(Passkeys.isPage(scheme: "https", host: "example.com", port: 0, of: page("about:blank")));
    }
}
