// Generated from Tests/SearchTests/ExtensionIdentityShimTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionIdentityShimTests
{
    [global::Xunit.Fact]
    public void testOAuthCallbackUsesOnlyTheExtensionsOwnHTTPSOrigin()
    {
        string id = "abcdefghijklmnopabcdefghijklmnop";
        var host = (id + ".chromiumapp.org");
        var valid = new[] { $"https://{(host)}/callback?code=fixture", $"https://{(host.uppercased())}:443/#state" };
        var invalid = new[] { $"http://{(host)}/", $"https://{(host)}:444/", $"https://fixture@{(host)}/", $"https://{(host)}.example.test/", "https://other.chromiumapp.org/", $"https://{(host)}./", $"https://sub.{(host)}/", "https://chromiumapp.org/", $"https://example.test/{(host)}" };
        foreach (var address in valid)
        {
            global::Xunit.Assert.True((ExtensionAuth.callback((new URL(@string: address) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), @for: id)), address);
        }
        foreach (var address in invalid)
        {
            global::Xunit.Assert.False((ExtensionAuth.callback((new URL(@string: address) ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), @for: id)), address);
        }
    }
}
