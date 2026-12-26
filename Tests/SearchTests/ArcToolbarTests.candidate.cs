// Generated from Tests/SearchTests/ArcToolbarTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ArcToolbarTests
{
    [global::Xunit.Fact]
    public async Task testBackgroundPageGetsItsHeaderColourWhenAttached()
    {
        await headerColourWhenAttached(siteOnly: true);
    }

    [global::Xunit.Fact]
    public async Task testPageColourWithTheWholeAddress()
    {
        await headerColourWhenAttached(siteOnly: false);
    }

    [global::Xunit.Fact]
    public void testPageTintInkOnMidGreys()
    {
        global::Xunit.Assert.False(PageTint.dark(new NSColor(white: 0.5, alpha: 1)));
        global::Xunit.Assert.False(PageTint.dark(new NSColor(srgbRed: 0.47, green: 0.47, blue: 0.47, alpha: 1)));
        global::Xunit.Assert.True(PageTint.dark(new NSColor(srgbRed: 0.44, green: 0.44, blue: 0.44, alpha: 1)));
        global::Xunit.Assert.True((PageTint.dark(new NSColor(srgbRed: 0.8, green: 0.0, blue: 0.0, alpha: 1))), "Red reads with white");
        global::Xunit.Assert.False((PageTint.dark(new NSColor(srgbRed: 1.0, green: 0.8, blue: 0.0, alpha: 1))), "Yellow reads with black");
    }

    [global::Xunit.Fact]
    public void testPageTintInkOverTheGround()
    {
        var faintBlack = new NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.2);
        global::Xunit.Assert.False((PageTint.dark(faintBlack, over: 1)), "A faint black over white is still light");
        global::Xunit.Assert.True(PageTint.dark(faintBlack, over: PageTint.darkGround));
        var clear = new NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0);
        global::Xunit.Assert.True((PageTint.dark(clear, over: PageTint.darkGround)), "A clear colour is the ground");
        global::Xunit.Assert.False(PageTint.dark(clear, over: 1));
    }
}
