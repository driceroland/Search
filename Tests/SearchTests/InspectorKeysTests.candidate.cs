// Generated from Tests/SearchTests/InspectorKeysTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

internal sealed class WKInspectorStandInView : NSView
{
}

public sealed class InspectorKeysTests
{
    [global::Xunit.Fact]
    public void testTheInspectorsOwnViewAndWhatIsInIt()
    {
        var inspector = new WKInspectorStandInView();
        var inside = new NSView();
        inspector.addSubview(inside);
        global::Xunit.Assert.True(ContentView.inInspector(inspector));
        global::Xunit.Assert.True(ContentView.inInspector(inside));
    }

    [global::Xunit.Fact]
    public void testAnythingElseIsNot()
    {
        global::Xunit.Assert.False(ContentView.inInspector(null));
        global::Xunit.Assert.False(ContentView.inInspector(new NSView()));
        global::Xunit.Assert.False(ContentView.inInspector(new NSTextView()));
        global::Xunit.Assert.False(ContentView.inInspector(new NSWindow()));
    }
}
