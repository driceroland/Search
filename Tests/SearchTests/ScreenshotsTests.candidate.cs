// Generated from Tests/SearchTests/ScreenshotsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ScreenshotsTests
{
    [global::Xunit.Fact]
    public void testNamedAsTheMacNamesThem()
    {
        foreach (var name in new[] { "Screenshot 2026-11-25 at 22.33.22.png", "Capture d’écran 2026-11-25 à 22.33.22.png", "Screen Shot 2019-01-02 at 10.00.00.png", "Bildschirmfoto 2026-11-25 um 22.33.22.png", "截屏2026-11-25 22.33.22.png" })
        {
            global::Xunit.Assert.True((Screenshots.named(name)), name);
        }
        foreach (var name in new[] { "Screenshot.png", "Screenshots of the app.png", "holiday.png", "Screenshot tips 2026.png" })
        {
            global::Xunit.Assert.False((Screenshots.named(name)), name);
        }
    }
}
