// Generated from Tests/SearchTests/DragStripDoubleClickTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DragStripDoubleClickTests
{
    private List<TrackingWindow> windows = new List<TrackingWindow> {  };

    private long eventNumber = 100;

    private IMP? originalIsActive;

    private NSApplication.ActivationPolicy? activationPolicy;

    private sealed class TrackingWindow : NSWindow
    {
        public long zoomCalls = 0;

        private bool simulatedZoomed = false;
    }

    [global::Xunit.Fact]
    public void testSwitchOffUnlessTurnedOn()
    {
        TestWorld.enter();
        string key = "tabs.doubleClickTitleBar";
        var saved = Store.settings.@object(forKey: key);
        try
        {
            Store.settings.removeObject(forKey: key);
            global::Xunit.Assert.False(new Preferences().tabRowDoubleClickLikeTitleBar);
            global::Xunit.Assert.True(SettingsIndex.find("title bar").contains((__swiftArg1_0) => (__swiftArg1_0.id == key)));
            global::Xunit.Assert.True(SettingsIndex.find("double click zoom").contains((__swiftArg2_0) => (__swiftArg2_0.id == key)));
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
        }
    }
}
