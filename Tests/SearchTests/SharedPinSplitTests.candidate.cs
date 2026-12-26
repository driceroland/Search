// Generated from Tests/SearchTests/SharedPinSplitTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SharedPinSplitTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<Tab> made = new List<Tab> {  };

    private List<Guid> added = new List<Guid> {  };

    private Action? restorePreferences;

    [global::Xunit.Fact]
    public void testThreePagesAtUnevenSizesSettleAndASpaceSwitchWritesNothingNew()
    {
        settles(pages: 3, at: new[] { 0.18, 0.69, 0.13 });
    }

    [global::Xunit.Fact]
    public void testFourPagesAtUnevenSizesSettleAndASpaceSwitchWritesNothingNew()
    {
        settles(pages: 4, at: new[] { 0.1, 0.25, 0.3, 0.35 });
    }

    private TabSplit? sharedSplit(List<TabSplit> splits, List<Tab> @in)
    {
        return splits.first((split) => split.tabs.allSatisfy((id) => (@in.first((__swiftArg1_0) => (__swiftArg1_0.id == id)).map((__swiftArg2_0) => ((__swiftArg2_0.pin != null) && __swiftArg2_0.everywhere)) == true)));
    }

    private Space addSpace(string name, Browser to, bool loaded = false)
    {
        var space = new Space(id: Guid.NewGuid(), name: name, colour: 1, sharesSignIns: true);
        Spaces.known[space.id] = space;
        to.spaces.append(space);
        added.append(space.id);
        if (loaded)
        {
            to.parked[space.id] = to.loadRow(space.id);
        }
        return space;
    }
}
