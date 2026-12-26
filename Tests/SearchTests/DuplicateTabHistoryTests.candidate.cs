// Generated from Tests/SearchTests/DuplicateTabHistoryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DuplicateTabHistoryTests
{
    [global::Xunit.Fact]
    public async Task testDuplicateKeepsBothDirectionsWithoutMovingTheSource()
    {
        await checkDuplicate(privateTab: false);
    }

    [global::Xunit.Fact]
    public async Task testPrivateDuplicateKeepsHistoryInItsPrivateStore()
    {
        await checkDuplicate(privateTab: true);
    }

    [global::Xunit.Fact]
    public async Task testDuplicateFromTabMenuKeepsSleepingTabsHistory()
    {
        await checkDuplicate(privateTab: false, sleepSource: true);
    }
}
