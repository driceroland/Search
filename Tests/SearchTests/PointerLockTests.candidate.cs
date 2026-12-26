// Generated from Tests/SearchTests/PointerLockTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PointerLockTests
{
    [global::Xunit.Fact]
    public void testOnlyTheFrontTabRightAfterInputAndNeverAnAgent()
    {
        global::Xunit.Assert.Null(PointerLock.refusal(agent: false, front: true, input: true));
        ((Action)(() => { var __swiftActual1 = PointerLock.refusal(agent: true, front: true, input: true); var __swiftExpected1 = "agent"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = PointerLock.refusal(agent: false, front: false, input: true); var __swiftExpected2 = "not in front"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = PointerLock.refusal(agent: false, front: true, input: false); var __swiftExpected3 = "no gesture"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testInputCountsForFiveSecondsWithoutBeingSpent()
    {
        var input = new PopupGesture();
        global::Xunit.Assert.False(input.recent(now: 10));
        input.@record(origin: "https://game.test:443", kind: "click", now: 10);
        global::Xunit.Assert.True(input.recent(now: 11));
        global::Xunit.Assert.True(input.take(origin: "https://game.test:443", now: 11));
        global::Xunit.Assert.True(input.recent(now: 14.9));
        global::Xunit.Assert.False(input.recent(now: 15.1));
        input.@record(origin: "https://game.test:443", kind: "input", now: 20);
        input.clear();
        global::Xunit.Assert.False(input.recent(now: 20.1));
    }
}
