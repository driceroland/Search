// Generated from Sources/DevToolsFull/DeveloperSourcesFolding.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct SourceFold(long startLine, long endLine, long start, long end, long lineEnd);

internal static class SourceFolding
{
    private static readonly HashSet<string> voidElements = new[] { "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr", "keygen", "!doctype" };

    public static HashSet<SourceFold> revealing(long offset, HashSet<SourceFold> @in)
    {
        return @in.filter((__swiftArg2_0) => ((__swiftArg2_0.start < offset) && (offset < __swiftArg2_0.lineEnd)));
    }

    public record struct FoldedLine(NSRange hidden, List<Piece> pieces)
    {
    }
}

internal sealed class SourceFoldLayout : NSObject, NSLayoutManagerDelegate
{
    public List<NSRange> hidden = new List<NSRange> {  };

    private Dictionary<long, double> widths = new Dictionary<long, double> {  };

    public NSRect layoutManager(NSLayoutManager layoutManager, long boundingBoxForControlGlyphAt, NSTextContainer @for, NSRect proposedLineFragment, NSPoint glyphPosition, long characterIndex)
    {
        return new NSRect(x: glyphPosition.x, y: 0, width: (widths[characterIndex] ?? 0), height: proposedLineFragment.height);
    }
}
