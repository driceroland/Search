// Generated from Tests/SearchTests/PinLoadingCloseTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinLoadingCloseTests
{
    private NWListener? listener;

    private List<NWConnection> held = new List<NWConnection> {  };

    [global::Xunit.Fact]
    public async Task testAPinPutToSleepMidLoadStopsLoading()
    {
        var tab = await loadingTab(await silent());
        tab.sleep(picture: null);
        global::Xunit.Assert.False((tab.loading), "asleep: not loading");
    }
}
