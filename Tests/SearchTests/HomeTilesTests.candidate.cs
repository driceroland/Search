// Generated from Tests/SearchTests/HomeTilesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HomeTilesTests
{
    private record struct HomePage(Browser browser, HomeTiles.Editing? editing = null, bool field = true) : View
    {
        public Browser browser { get; init; } = browser;
        public View body
        {
            get
            {
                return new ZStack(() => { Palette.ground; new HomeTiles(browser: browser, editorForTest: editing); if (field) {     new Omnibox(browser: browser, over: false); } });
            }
        }
    }

    private void await_(Action work)
    {
        var done = expectation(description: "adopted");
        new Task(() => { await work(); done.fulfill(); });
        wait(@for: new[] { done }, timeout: 5);
    }
}
