// Generated from Tests/SearchTests/AdWallsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AdWallsTests
{
    private readonly string heymatic = "(function () { var r = true, o = true;\n  return r && \"function\" != typeof googletag.getVersion || o && (\"undefined\" == typeof adsbygoogle || null == adsbygoogle); })()";

    [global::Xunit.Fact]
    public void testScriptsFollowShieldAndItsPause()
    {
        var shield = Shield.shared;
        var was = shield.enabled;
        var paused = shield.isPaused(on: "youmath.it");
        try
        {
            shield.enabled = true;
            shield.pause("youmath.it", false);
            ((Action)(() => { var __swiftActual5 = AdWalls.scripts(@for: "youmath.it").count; var __swiftExpected5 = 1; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
            ((Action)(() => { var __swiftActual6 = AdWalls.scripts(@for: "example.com").count; var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
            shield.pause("youmath.it", true);
            ((Action)(() => { var __swiftActual7 = AdWalls.scripts(@for: "youmath.it").count; var __swiftExpected7 = 0; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
            shield.pause("youmath.it", false);
            shield.enabled = false;
            ((Action)(() => { var __swiftActual8 = AdWalls.scripts(@for: "youmath.it").count; var __swiftExpected8 = 0; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        }
        finally
        {
            shield.enabled = was;
            shield.pause("youmath.it", paused);
        }
    }
}
