// Generated from Tests/SearchTests/AgentTrustTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AgentTrustTests
{
    public static AgentLauncher signed(string requirement = claude)
    {
        var @out = new AgentLauncher(path: "/Users/someone/.local/share/claude/versions/2.1.139", identifier: "com.anthropic.claude-code", team: "Q6L2SF6YDW", signer: "Developer ID Application: Anthropic PBC (Q6L2SF6YDW)", requirement: requirement, adhoc: false, signed: true);
        @out.unrememberable = AgentLauncher.refusal(signed: true, adhoc: false, team: @out.team, identifier: @out.identifier, path: @out.path);
        return @out;
    }

    [global::Xunit.Fact]
    public void testMatchingAndNonMatchingRequirements()
    {
        var sleep = new Process();
        sleep.executableURL = new URL(fileURLWithPath: "/bin/sleep");
        sleep.arguments = new[] { "10" };
        sleep.run();
        try
        {
            var code = (AgentIdentity.code(pid: sleep.processIdentifier) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            global::Xunit.Assert.True(AgentIdentity.passes(code, "identifier \"com.apple.sleep\" and anchor apple"));
            global::Xunit.Assert.False((AgentIdentity.passes(code, Self.claude)), "macOS's sleep isn't Claude Code");
            global::Xunit.Assert.False(AgentIdentity.passes(code, "identifier \"com.apple.sleep\" and certificate leaf[subject.OU] = Q6L2SF6YDW"));
            global::Xunit.Assert.False((AgentIdentity.passes(code, "not a requirement (")), "a requirement that doesn't parse passes nothing");
            global::Xunit.Assert.False(AgentIdentity.passes(code, ""));
            var said = AgentIdentity.describe(code);
            ((Action)(() => { var __swiftActual1 = said.identifier; var __swiftExpected1 = "com.apple.sleep"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            global::Xunit.Assert.True(said.signed);
            global::Xunit.Assert.True((said.unrememberable) is not null, "one of macOS's own programs has no team: never remembered");
        }
        finally
        {
            sleep.terminate();
        }
    }

    [global::Xunit.Fact]
    public void testOnlyALauncherThatCanBeIsRemembered()
    {
        var trust = new AgentTrust(vault: new MemoryVault());
        var unsigned = Self.signed("cdhash H\"0123\"");
        unsigned.adhoc = true;
        unsigned.team = "";
        unsigned.unrememberable = AgentLauncher.refusal(signed: true, adhoc: true, team: "", identifier: "a.out", path: "/tmp/a.out");
        global::Xunit.Assert.False(trust.remember(client: "Claude Code", launcher: unsigned));
        global::Xunit.Assert.True(trust.remembered.isEmpty);
    }

    [global::Xunit.Fact]
    public void testTurningTheSettingOffForgetsEveryone()
    {
        var vault = new MemoryVault();
        var trust = new AgentTrust(vault: vault);
        trust.remember(client: "Claude Code", launcher: Self.signed());
        trust.forgetAll();
        global::Xunit.Assert.True(trust.remembered.isEmpty);
        global::Xunit.Assert.Null(vault.data);
        global::Xunit.Assert.True(new AgentTrust(vault: vault).remembered.isEmpty);
    }

    [global::Xunit.Fact]
    public void testASimulatedEntryIsATestRunsOnly()
    {
        var entry = new RememberedAgent(client: "Claude Code", requirement: "cdhash H\"00\"", team: "TESTTEAM", identifier: "probe", signer: "a probe", path: "", added: DateTimeOffset.UtcNow, used: DateTimeOffset.UtcNow, simulated: true);
        var adhoc = Self.signed("cdhash H\"00\"");
        adhoc.unrememberable = "not signed";
        global::Xunit.Assert.Null(AgentTrust.match(client: "Claude Code", launcher: adhoc, passed: new[] { "cdhash H\"00\"" }, among: new[] { entry }, testing: false));
        global::Xunit.Assert.NotNull(AgentTrust.match(client: "Claude Code", launcher: adhoc, passed: new[] { "cdhash H\"00\"" }, among: new[] { entry }, testing: true));
    }

    [global::Xunit.Fact]
    public void testItRunsOut()
    {
        var vault = new MemoryVault();
        var granted = DateTimeOffset.UtcNow.addingTimeInterval((-(86_400 * 29)));
        var trust = new AgentTrust(vault: vault, now: granted);
        trust.remember(client: "Claude Code", launcher: Self.signed(), now: granted);
        TimeInterval day = 86_400;
        bool admitted(DateTimeOffset at)
        {
            return (AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: new[] { Self.claude }, among: trust.remembered, testing: false, now: at) != null);
        }
        global::Xunit.Assert.True(admitted(at: granted.addingTimeInterval((6 * day))));
        global::Xunit.Assert.False((admitted(at: granted.addingTimeInterval((7 * day)))), "7 days unused");
        foreach (var days in stride(from: 5.0, through: 25.0, by: 5.0))
        {
            trust.used(trust.remembered[0], now: granted.addingTimeInterval((days * day)));
        }
        global::Xunit.Assert.True(admitted(at: granted.addingTimeInterval((29 * day))));
        global::Xunit.Assert.False((admitted(at: granted.addingTimeInterval((30 * day)))), "30 days after it was granted");
        ((Action)(() => { var __swiftActual3 = trust.remembered[0].expires; var __swiftExpected3 = granted.addingTimeInterval((30 * day)); global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.True(new AgentTrust(vault: vault, now: granted.addingTimeInterval((31 * day))).remembered.isEmpty);
        global::Xunit.Assert.Null(vault.data);
    }
}
