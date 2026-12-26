// Generated from Tests/SearchTests/ExtensionRuleRedirectTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionRuleRedirectTests
{
    private readonly string @base = "chrome-extension://offmcbeojiklcpoccgcjapoofafkhjje";
}

public sealed class ExtensionMisreadRulesTests
{
    [global::Xunit.Fact]
    public void testOwnAudioKeepsAllows()
    {
        Dictionary<string, Any> audio = new Dictionary<string, Any> { ["initiatorDomains"] = new[] { "open.spotify.com" }, ["resourceTypes"] = new[] { "media" }, ["urlFilter"] = "||scdn.co/audio/" };
        global::Xunit.Assert.False(ExtensionShims.misreadByWebKit(rule("allow", audio)));
        global::Xunit.Assert.False(ExtensionShims.misreadByWebKit(rule("allowAllRequests", audio)));
        global::Xunit.Assert.False(ExtensionShims.misreadByWebKit(rule("modifyHeaders", audio)));
        global::Xunit.Assert.True(ExtensionShims.misreadByWebKit(rule("block", audio)));
    }
}
