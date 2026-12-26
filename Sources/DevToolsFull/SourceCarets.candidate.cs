// Generated from Sources/DevToolsFull/SourceCarets.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class SourceCarets
{
    public static List<long> moveVertically(List<NSRange> carets, long by, NSString @in)
    {
        List<long> @out = new List<long> {  };
        foreach (var caret in normalize(carets))
        {
            var from = ((by < 0) ? caret.location : new NSMaxRange(caret));
            var place = lineAndColumn(from, @in: @in);
            var target = (index(line: (place.line + by), column: place.column, @in: @in) ?? from);
            @out.append(target);
        }
        return new Array(new Set(@out)).sorted();
    }
}
