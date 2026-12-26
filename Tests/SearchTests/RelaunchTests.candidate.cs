// Generated from Tests/SearchTests/RelaunchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class RelaunchTests
{
    private Uri folder;

    [global::Xunit.Fact]
    public void testArgumentsPassEverythingAsArgumentsNotScript()
    {
        var open = new[] { "/usr/bin/open", "/Apps/Se$(arch)arch \"x\".app" };
        var arguments = Relaunch.arguments(pid: 4242, bundleIdentifier: "com.officecommun.search", open: open);
        ((Action)(() => { var __swiftActual1 = arguments; var __swiftExpected1 = (new[] { "-c", Relaunch.script, "sh", "4242", "com.officecommun.search" } + open); global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.False(Relaunch.script.contains("Apps"));
        ((Action)(() => { var __swiftActual2 = Relaunch.arguments(pid: 1, bundleIdentifier: null, open: new[] { "/usr/bin/true" })[4]; var __swiftExpected2 = ""; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    private int gonePid()
    {
        var done = new Process();
        done.executableURL = new URL(fileURLWithPath: "/usr/bin/true");
        done.run();
        done.waitUntilExit();
        return done.processIdentifier;
    }
}
