// Generated from Tests/SearchTests/FieldFinishTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FieldFinishTests
{
    [global::Xunit.Fact]
    public void testLauncherReturnOnAFinishedAddressGoesToTheWww()
    {
        withBrowser((browser, launcher) => { launcher.show(); launcher.type("tubefin"); ((Action)(() => { var __swiftActual1 = launcher.completed; var __swiftExpected1 = "tubefinish.example"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))(); launcher.submit(); ((Action)(() => { var __swiftActual2 = browser.active?.address; var __swiftExpected2 = page; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))(); });
    }
}
