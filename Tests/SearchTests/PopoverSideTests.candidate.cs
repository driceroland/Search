// Generated from Tests/SearchTests/PopoverSideTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PopoverSideTests
{
    private NSRect button(double x, double y)
    {
        return new NSRect(x: (x - 13), y: (y - 13), width: 26, height: 26);
    }

    private NSRect farRoom
    {
        get
        {
            return new NSRect(x: farScreen.minX, y: (farScreen.minY + 70), width: farScreen.width, height: ((farScreen.height - 70) - 25));
        }
    }

    private Func<List<(NSRect frame, NSRect room)>>? realScreens;

    private (NSView button, NSView column, NSView content) foot(NSView column = new NSView())
    {
        var content = new NSView(frame: new NSRect(x: 0, y: 0, width: 400, height: 300));
        column.frame = new NSRect(x: 0, y: 0, width: 220, height: 300);
        var wrap = new NSView(frame: new NSRect(x: 10, y: 10, width: 26, height: 26));
        var button = new NSView(frame: wrap.bounds);
        content.addSubview(column);
        column.addSubview(wrap);
        wrap.addSubview(button);
        return (button, column, content);
    }
}
