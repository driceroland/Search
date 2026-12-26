// Generated from Tests/SearchTests/SleepFrontTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SleepFrontTests
{
    private Browser browser;

    [global::Xunit.Fact]
    public void testTheCommandHasNoKeyUntilYouGiveOne()
    {
        var command = (Command.named("tabs.sleep") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = command.title; var __swiftExpected1 = "Put Tab to Sleep"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.Null(command.defaultKey);
    }
}
