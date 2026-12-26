// Generated from Tests/SearchTests/ExtensionWorkerPortTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionWorkerPortTests
{
    [global::Xunit.Fact]
    public async Task testNativeGenerationCatchesLateSubscribersAndIsolatesExtensions()
    {
        var recovery = new ExtensionWorkerRecovery();
        ((Action)(() => { var __swiftActual1 = recovery.generation(@for: "first"); var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        recovery.restarted("first");
        var late = await recovery.observe("first", generation: 0, token: "old-page");
        ((Action)(() => { var __swiftActual2 = late; var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = recovery.generation(@for: "second"); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        recovery.restarted("first");
        var twice = await recovery.observe("first", generation: 1, token: "old-page");
        ((Action)(() => { var __swiftActual4 = twice; var __swiftExpected4 = 2; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
