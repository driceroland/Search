// Generated from Tests/SearchTests/PasskeyDelegationTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PasskeyDelegationTests
{
    [global::Xunit.Fact]
    public async Task testTheFrameThatAskedNotItsNeighbour()
    {
        string meta = "https://accounts.example";
        var frames = ("<iframe srcdoc=\"x\" src=\"https://accounts.example/a\"></iframe>" + "<iframe srcdoc=\"x\" src=\"https://accounts.example/b\" allow=\"publickey-credentials-get\"></iframe>");
        var result = await allowed(frames, @for: meta, index: 0);
        global::Xunit.Assert.False((result), "its neighbour was allowed, not it");
        result = await allowed(frames, @for: meta, index: 1);
        global::Xunit.Assert.True(result);
        result = await allowed(frames, @for: meta, index: 5);
        global::Xunit.Assert.False((result), "no such frame");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/\" allow=\"publickey-credentials-get https://ACCOUNTS.example/\"></iframe>", @for: meta);
        global::Xunit.Assert.True((result), "an origin in the list is read as an address");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/\" allow=\"publickey-credentials-get 'SRC'\"></iframe>", @for: meta);
        global::Xunit.Assert.True((result), "'src' in any case");
    }

    [global::Xunit.Fact]
    public async Task testOnlyAFrameThePageAllowed()
    {
        string meta = "https://accounts.example";
        string allowedFrame = "<iframe srcdoc=\"x\" src=\"https://accounts.example/login\" allow=\"publickey-credentials-get\"></iframe>";
        var result = await allowed(allowedFrame, @for: meta);
        global::Xunit.Assert.True(result);
        result = await allowed(allowedFrame, @for: "https://other.example");
        global::Xunit.Assert.False((result), "another site's frame isn't the one allowed");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/login\"></iframe>", @for: meta);
        global::Xunit.Assert.False((result), "no allow attribute");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/\" allow=\"publickey-credentials-get 'none'\"></iframe>", @for: meta);
        global::Xunit.Assert.False((result), "'none'");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/\" allow=\"publickey-credentials-get https://else.example\"></iframe>", @for: meta);
        global::Xunit.Assert.False((result), "a list that doesn't name it");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/\" allow=\"camera; publickey-credentials-get *\"></iframe>", @for: meta);
        global::Xunit.Assert.True((result), "a list that allows everyone");
        result = await allowed("<iframe srcdoc=\"x\" src=\"https://accounts.example/\" allow=\"publickey-credentials-create\"></iframe>", @for: meta);
        global::Xunit.Assert.False((result), "making a passkey isn't signing in");
    }
}
