// Generated from Tests/SearchTests/SharedPinReuseTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SharedPinReuseTests
{
    private record struct Scene(Browser browser, NSWindow window, Search.Tab pin, PageView web, Guid first, Guid second, Search.Tab.ID other, Func<bool> loadedAgain)
    {
        public Browser browser { get; init; } = browser;
        public NSWindow window { get; init; } = window;
        public Search.Tab pin { get; init; } = pin;
        public PageView web { get; init; } = web;
        public Guid first { get; init; } = first;
        public Guid second { get; init; } = second;
        public Search.Tab.ID other { get; init; } = other;
        public Func<bool> loadedAgain { get; init; } = loadedAgain;
    }

    private async Task uncovered(Search.Tab pin)
    {
        await waitFor(() => (pin.cover == null));
        global::Xunit.Assert.Null(pin.cover);
    }
}
