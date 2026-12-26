// Generated from Tests/SearchTests/LikeArcTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LikeArcTests
{
    [global::Xunit.Fact]
    public void testSetUpNamesEveryChangeAndUndoPutsItBack()
    {
        var browser = new Browser(@record: new WindowRecord());
        try
        {
            var prefs = browser.prefs;
            unlike(prefs);
            var changed = LikeArc.shared.setUp(prefs);
            assertArc(prefs);
            ((Action)(() => { var __swiftActual1 = changed; var __swiftExpected1 = new[] { "tabs on the left", "Spaces", "pinned rows", "pins keep their site", "the floating new tab", "tabs close after 12 hours", "the video floats on its own", "swipe back closes a link's tab", "Shift-click peeks at a link" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            global::Xunit.Assert.True(LikeArc.shared.undoable(prefs));
            LikeArc.shared.undo(prefs);
            assertUnlike(prefs);
            global::Xunit.Assert.False(LikeArc.shared.undoable(prefs));
        }
        finally
        {
            browser.closeAll();
        }
    }

    [global::Xunit.Fact]
    public void testFindASettingFindsItByArcsWords()
    {
        foreach (var words in new[] { "arc", "auto archive", "peek" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg2_0) => (__swiftArg2_0.id == "arc.setup"))), words);
        }
    }
}
