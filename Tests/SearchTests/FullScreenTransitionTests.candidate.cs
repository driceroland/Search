// Generated from Tests/SearchTests/FullScreenTransitionTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FullScreenTransitionTests
{
    private sealed class Fake : NSObject, NSWindowDelegate
    {
        public long askedToClose = 0;

        public bool windowShouldClose(NSWindow sender)
        {
            askedToClose += 1;
            return false;
        }
    }

    [global::Xunit.Fact]
    public void testFullScreenIsLeftToMacOS()
    {
        var window = window();
        FullScreenTransition.adopt(window);
        global::Xunit.Assert.Null(window.@delegate?.customWindowsToEnterFullScreen(@for: window));
        global::Xunit.Assert.Null(window.@delegate?.customWindowsToExitFullScreen(@for: window));
    }
}
