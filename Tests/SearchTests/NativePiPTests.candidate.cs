// Generated from Tests/SearchTests/NativePiPTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NativePiPTests
{
    [global::Xunit.Fact]
    public void testScriptsAskOnlyForPictureInPicture()
    {
        var on = NativePiP.script(toggle: false);
        global::Xunit.Assert.True(on.contains("var toggle = false"));
        global::Xunit.Assert.True(NativePiP.script(toggle: true).contains("var toggle = true"));
        global::Xunit.Assert.True(on.contains("webkitSetPresentationMode('picture-in-picture')"));
        global::Xunit.Assert.False(on.contains("fullscreen"));
        global::Xunit.Assert.True(NativePiP.off.contains("webkitSetPresentationMode('inline')"));
        global::Xunit.Assert.True(MediaKeys.watch.contains("webkitPresentationMode === 'picture-in-picture'"));
    }

    private sealed class SpaceWindow : NSWindow
    {
        public bool fakeVisible = true;

        public bool fakeOnActiveSpace = true;

        public bool fakeMiniaturized = false;
    }

    [global::Xunit.Fact]
    public void testIframeFloatIsolationScriptAndSubframeWatch()
    {
        var js = Isolate.frameOn(url: "https://youtube.googleapis.com/embed/abc?q=\"1\"");
        global::Xunit.Assert.True(js.contains("office-floating"));
        global::Xunit.Assert.True(js.contains("data-office-float"));
        global::Xunit.Assert.True(js.contains("\\\"1\\\""));
        global::Xunit.Assert.True(Isolate.frameGone.contains("iframe[data-office-float]"));
        global::Xunit.Assert.True(Isolate.videoArea(quietly: true).contains("__officeFloatOnly"));
        global::Xunit.Assert.True(MediaKeys.watch.contains("pagehide"));
        global::Xunit.Assert.True(Isolate.off.contains("v.tagName !== 'VIDEO'"));
    }
}
