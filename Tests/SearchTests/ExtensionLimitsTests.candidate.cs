// Generated from Tests/SearchTests/ExtensionLimitsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionLimitsTests
{
    [global::Xunit.Fact]
    public void testBlockingStillSaidAndBothTogether()
    {
        Dictionary<string, Any> ubo = new Dictionary<string, Any> { ["manifest_version"] = 2, ["name"] = "uBlock Origin", ["permissions"] = new[] { "webRequest", "webRequestBlocking" } };
        global::Xunit.Assert.NotNull(Extensions.cantDo(ubo, macOS: 26)?.range(of: "Can’t block requests"));
        var both = bitwarden;
        both["permissions"] = new[] { "webRequestBlocking" };
        var said = (Extensions.cantDo(both, macOS: 15) ?? "");
        global::Xunit.Assert.True(((said.contains("Can’t block requests") && said.contains("WebAssembly"))), said);
    }
}
