// Generated from Tests/SearchTests/WakeLatencyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WakeLatencyTests
{
    private Browser browser;

    private NSWindow window;

    private SlowServer server;

    [global::Xunit.Fact]
    public async Task testAWokenPageLoadsAsSoonAsItsViewIsInAWindow()
    {
        var tab = asleep();
        tab.wake();
        attach(tab);
        global::Xunit.Assert.False((tab.web.isLoading), "not in the very step the view lands (see PageView.viewDidMoveToWindow)");
        await withCheckedContinuation((done) => DispatchQueue.main.async(() => done.resume()));
        global::Xunit.Assert.True((tab.web.isLoading), "The page should be asked for as the view lands, not on a timer's tick");
    }
}
