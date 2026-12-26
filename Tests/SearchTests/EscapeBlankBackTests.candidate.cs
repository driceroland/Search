// Generated from Tests/SearchTests/EscapeBlankBackTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class EscapeBlankBackTests
{
    [global::Xunit.Fact]
    public void testPinsPutDownAreNotWoken()
    {
        var gmail = pin("gmail", at: new Date(timeIntervalSinceNow: (-10)));
        var classroom = pin("classroom", at: new Date(timeIntervalSinceNow: (-20)));
        var blank = new Tab();
        blank.touch();
        global::Xunit.Assert.True(gmail.asleep);
        global::Xunit.Assert.True((Browser.escapeBack(from: blank, among: new[] { gmail, classroom, blank })) is null, "the New Tab stays, nothing opens");
    }
}
