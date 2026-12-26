// Generated from Tests/SearchTests/LiveIconTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LiveIconTests
{
    private NSImage image(NSColor colour)
    {
        var image = new NSImage(size: new NSSize(width: 16, height: 16));
        image.lockFocus();
        colour.setFill();
        new NSRect(x: 0, y: 0, width: 16, height: 16).fill();
        image.unlockFocus();
        return image;
    }

    [global::Xunit.Fact]
    public void testATabWithoutALiveIconTakesTheSitesAsBefore()
    {
        var plain = tab(at: "https://mail.example/mail/u/0/");
        global::Xunit.Assert.Null(plain.liveIcon);
        global::Xunit.Assert.False(plain.keepsLiveIcon());
        plain.adoptIcon();
        global::Xunit.Assert.Null(plain.liveIcon);
    }
}
