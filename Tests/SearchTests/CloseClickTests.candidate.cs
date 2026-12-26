// Generated from Tests/SearchTests/CloseClickTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CloseClickTests
{
    private List<NSWindow> windows = new List<NSWindow> {  };

    private IMP? originalIsActive;

    private NSApplication.ActivationPolicy? activationPolicy;

    private long eventNumber = 300;

    private sealed class Log
    {
        public List<string> heard = new List<string> {  };
    }

    private record struct Tab(Log log, bool armed) : View
    {
        public Log log { get; init; } = log;
        public bool armed { get; init; } = armed;
        private bool selectedOnPress = false;
    }
}
