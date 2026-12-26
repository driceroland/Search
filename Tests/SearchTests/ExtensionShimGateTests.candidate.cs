// Generated from Tests/SearchTests/ExtensionShimGateTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionShimGateTests
{
    [global::Xunit.Fact]
    public void testFamilies()
    {
        ((Action)(() => { var __swiftActual1 = ExtensionShims.family(of: "system.cpu.getInfo"); var __swiftExpected1 = "system.cpu"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = ExtensionShims.family(of: "system.display.getInfo"); var __swiftExpected2 = "system.display"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = ExtensionShims.family(of: "fontSettings.getFontList"); var __swiftExpected3 = "fontSettings"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = ExtensionShims.family(of: "history.search"); var __swiftExpected4 = "history"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
