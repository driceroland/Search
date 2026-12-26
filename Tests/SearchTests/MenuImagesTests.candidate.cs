// Generated from Tests/SearchTests/MenuImagesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class MenuImagesTests
{
    [global::Xunit.Fact]
    public void testAnItemAsksForItsImage()
    {
        var item = new NSMenuItem(title: "x", action: null, keyEquivalent: "");
        global::Xunit.Assert.False((item.drawsImage), "no image, nothing drawn");
        item.image = new NSImage(size: new NSSize(width: 16, height: 16));
        item.showImageAlways();
        global::Xunit.Assert.True(item.drawsImage);
    }
}
