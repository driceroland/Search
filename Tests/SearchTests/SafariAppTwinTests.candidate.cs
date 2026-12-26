// Generated from Tests/SearchTests/SafariAppTwinTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SafariAppTwinTests
{
    [global::Xunit.Fact]
    public void testTwinFoundAmongInstalled()
    {
        var grammarly = store("Grammarly: AI Writing Assistant and Grammar Checker App");
        var installed = new[] { store("uBlock Origin Lite", id: new String(repeating: "b", count: 32)), grammarly };
        ((Action)(() => { var __swiftActual6 = SafariApps.twin(of: "Grammarly for Safari", id: "local-x", among: installed)?.id; var __swiftExpected6 = grammarly.id; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.Null(SafariApps.twin(of: "Wipr", id: "local-y", among: installed));
        global::Xunit.Assert.Null(SafariApps.twin(of: grammarly.name, id: grammarly.id, among: new[] { grammarly }));
    }

    [global::Xunit.Fact]
    public void testTheOtherWayRoundSaysWhereItCameFrom()
    {
        var fromApp = store("Grammarly for Safari", id: "local-g");
        fromApp.fromStore = false;
        fromApp.fromApp = "Grammarly for Safari";
        var twin = SafariApps.twin(of: "Grammarly: AI Writing Assistant", id: new String(repeating: "c", count: 32), among: new[] { fromApp });
        ((Action)(() => { var __swiftActual7 = twin?.id; var __swiftExpected7 = "local-g"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = twin.map(SafariApps.twinLine); var __swiftExpected8 = "“Grammarly for Safari” is added from the Safari extension in “Grammarly for Safari”: with this one too, both would run."; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = SafariApps.twinLine(store("Grammarly")); var __swiftExpected9 = "“Grammarly” is added from the Chrome Web Store: with this one too, both would run."; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }
}
