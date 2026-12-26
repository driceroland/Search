// Generated from Tests/SearchTests/AlertCallTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AlertCallTests
{
    [global::Xunit.Fact]
    public void testAlertInACallsProcessIsAnsweredAtOnce()
    {
        global::Xunit.Assert.True(Dialogs.stopsCall(process: 4012, calls: new[] { 3990, 4012 }));
    }

    [global::Xunit.Fact]
    public void testAlertInAnotherProcessWaits()
    {
        global::Xunit.Assert.False(Dialogs.stopsCall(process: 4012, calls: new[] { 3990 }));
    }

    [global::Xunit.Fact]
    public void testPageWithNoProcessWaits()
    {
        global::Xunit.Assert.False(Dialogs.stopsCall(process: null, calls: new[] { 3990 }));
    }
}
