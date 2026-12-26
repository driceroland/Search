// Generated from Tests/SearchTests/IconBackdropTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class IconBackdropTests
{
    private NSImage icon(NSColor colour, NSColor? ring = null)
    {
        return new NSImage(size: new NSSize(width: 32, height: 32), flipped: false, (rect) => { colour.setFill(); new NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill(); if ((ring is { } __swiftOptional1)) {     __swiftOptional1.setStroke();     var path = new NSBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3));     path.lineWidth = 4;     path.stroke(); } return true; });
    }
}
