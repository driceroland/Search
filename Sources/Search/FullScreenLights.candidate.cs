// Generated from Sources/Search/FullScreenLights.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct FullScreenLights(bool vertical) : NSViewRepresentable
{
    public Row makeNSView(Context context)
    {
        return new Row(vertical: vertical);
    }

    public void updateNSView(Row row, Context context)
    {
        if ((row.vertical != vertical))
        {
            row.vertical = vertical;
            row.needsLayout = true;
        }
    }

    public sealed class Row : NSView
    {
        public bool vertical;

        private readonly List<(NSButton button, Glyph? glyph)> controls;

        private NSTrackingArea? hoverArea;

        private static readonly NSImage exitFullScreenGlyph = () => { var image = new NSImage(size: new NSSize(width: 9, height: 9), flipped: false)((rect) => { var corners = new NSBezierPath(); double inset = 0.35; corners.move(to: new NSPoint(x: rect.minX, y: (rect.midY + inset))); corners.line(to: new NSPoint(x: (rect.midX - inset), y: (rect.midY + inset))); corners.line(to: new NSPoint(x: (rect.midX - inset), y: rect.maxY)); corners.close(); corners.move(to: new NSPoint(x: rect.maxX, y: (rect.midY - inset))); corners.line(to: new NSPoint(x: (rect.midX + inset), y: (rect.midY - inset))); corners.line(to: new NSPoint(x: (rect.midX + inset), y: rect.minY)); corners.close(); NSColor.black.setFill(); corners.fill(); return true; }); image.isTemplate = true; return image; }();
    }
}
