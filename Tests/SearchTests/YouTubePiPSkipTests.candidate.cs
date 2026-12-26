// Generated from Tests/SearchTests/YouTubePiPSkipTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class YouTubePiPSkipTests
{
    [global::Xunit.Fact]
    public void testFloatingWindowOffersOnlyTheFloatedPlayersEnabledSkipButton()
    {
        var context = context();
        var available = YouTubePiPSkip.floating(hosts: hosts);
        var arm = YouTubePiPSkip.floating(hosts: hosts, arm: true);
        context.evaluateScript("visibility = 'hidden'");
        global::Xunit.Assert.True(context.evaluateScript(available).toBool());
        global::Xunit.Assert.True(context.evaluateScript("key === null").toBool());
        foreach (var condition in new[] { "ad = false", "disabled = true", "laidOut = false", "opacity = '0'", "floated = false", "occupied = true", "location.hostname = 'accounts.youtube.com'" })
        {
            context.evaluateScript(("ad = true; disabled = false; laidOut = true; opacity = '1'; floated = true; occupied = false; " + condition));
            global::Xunit.Assert.False((context.evaluateScript(arm).toBool()), condition);
        }
        global::Xunit.Assert.True(context.evaluateScript("key === null").toBool());
    }

    [global::Xunit.Fact]
    public void testAccessKeyIsTemporaryAndOnlyTrustedActivationClearsItEarly()
    {
        var context = context();
        var arm = YouTubePiPSkip.floating(hosts: hosts, arm: true);
        context.evaluateScript("key = 'x'");
        ((Action)(() => { var __swiftActual1 = context.evaluateScript(arm).toString(); var __swiftExpected1 = "control-option"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        context.evaluateScript("listener({isTrusted: false})");
        ((Action)(() => { var __swiftActual2 = context.evaluateScript("key").toString(); var __swiftExpected2 = YouTubePiPSkip.accessKey; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        context.evaluateScript("listener({isTrusted: true})");
        global::Xunit.Assert.True(context.evaluateScript("key === 'x' && listener === null && timeout === null").toBool());
        context.evaluateScript("key = null; label = '⌃9'");
        ((Action)(() => { var __swiftActual3 = context.evaluateScript(arm).toString(); var __swiftExpected3 = "control"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        context.evaluateScript("timeout()");
        global::Xunit.Assert.True(context.evaluateScript("key === null && listener === null").toBool());
    }

    [global::Xunit.Fact]
    public void testUnrecognizedAccessKeyModifiersLeaveTheButtonAlone()
    {
        var context = context();
        context.evaluateScript("label = ''; key = 'x'");
        global::Xunit.Assert.False(context.evaluateScript(YouTubePiPSkip.floating(hosts: hosts, arm: true)).toBool());
        global::Xunit.Assert.True(context.evaluateScript("key === 'x' && listener === null && timeout === null").toBool());
    }
}
