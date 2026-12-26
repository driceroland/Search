// Generated from Tests/SearchTests/WhatsNewTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class WhatsNewTests
{
    [global::Xunit.Fact]
    public void testLatestIsTheNewestReleaseNotAfterTheVersion()
    {
        ((Action)(() => { var __swiftActual5 = WhatsNew.latest(@for: "1.0.22")?.version; var __swiftExpected5 = "1.0.22"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = WhatsNew.latest(@for: "1.0.22.1")?.version; var __swiftExpected6 = "1.0.22"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = WhatsNew.latest(@for: "9.0")?.version; var __swiftExpected7 = WhatsNew.releases.first?.version; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = WhatsNew.latest(@for: "dev")?.version; var __swiftExpected8 = WhatsNew.releases.first?.version; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
    }

    [global::Xunit.Fact]
    public void testURLBarFindsTheAddressBar()
    {
        foreach (var words in new[] { "url bar", "address bar", "url field" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg11_0) => (__swiftArg11_0.id == "address.shown"))), words);
        }
    }

    [global::Xunit.Fact]
    public void testRoomierPinSquares()
    {
        ((Action)(() => { var __swiftActual12 = SideBar.square(roomy: false); var __swiftExpected12 = 34; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = SideBar.square(roomy: true); var __swiftExpected13 = 44; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        ((Action)(() => { var __swiftActual14 = (SideBar.square(roomy: true) / SideBar.square)(roomy: false); var __swiftExpected14 = (36 / 28); global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14, 0.02); }))();
    }
}
