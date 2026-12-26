// Generated from Tests/SearchTests/GroupHeadingDropTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class GroupHeadingDropTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private Action? restorePreferences;

    [global::Xunit.Fact]
    public void testAHeadingsDragIsReadBack()
    {
        var id = Guid.NewGuid();
        ((Action)(() => { var __swiftActual1 = GroupHeadingShared.carried(GroupHeadingShared.carrying(id)); var __swiftExpected1 = id; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.Null(GroupHeadingShared.carried("https://example.com/"));
        global::Xunit.Assert.Null(GroupHeadingShared.carried("search-group:nope"));
    }
}
