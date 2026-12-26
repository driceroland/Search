// Generated from Tests/SearchTests/IPhoneAskTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class IPhoneAskTests
{
    private UserDefaults store;

    private readonly string suite = $"com.officecommun.search.iphoneask-tests-{(getpid())}";

    [global::Xunit.Fact]
    public void testOpenUntilJoinedOrDismissed()
    {
        global::Xunit.Assert.True(IPhoneAsk.open(store));
        IPhoneAsk.dismiss(store);
        global::Xunit.Assert.False(IPhoneAsk.open(store));
        global::Xunit.Assert.False(IPhoneAsk.onNewTab(store));
    }

    [global::Xunit.Fact]
    public void testNewTabForThreeDaysFromFirstSeen()
    {
        var start = new Date(timeIntervalSince1970: 2_000_000_000);
        global::Xunit.Assert.True(IPhoneAsk.onNewTab(store, now: start));
        IPhoneAsk.seenOnNewTab(store, now: start);
        IPhoneAsk.seenOnNewTab(store, now: start.addingTimeInterval(86_400));
        global::Xunit.Assert.True(IPhoneAsk.onNewTab(store, now: start.addingTimeInterval((2.9 * 86_400))));
        global::Xunit.Assert.False(IPhoneAsk.onNewTab(store, now: start.addingTimeInterval((3.1 * 86_400))));
    }
}
