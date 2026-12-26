// Generated from Sources/DevToolsFull/DeveloperSourcesFormatting.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct FormattedSource(string text, List<long?> origins);

internal static class SourceFormatter
{
    public struct Writer
    {
        public List<ushort> @out = new List<ushort> {  };

        public List<long?> origins = new List<long?> { null };

        public bool atLineStart = true;

        public bool pendingSpace = false;

        public long indent = 0;

        public long inline = 0;

        private long blankLines = 0;

        public Writer()
        {
            @out.reserveCapacity((1 << 16));
        }

        public void newline()
        {
            if ((inline > 0))
            {
                pendingSpace = true;
                return;
            }
            if (!((!atLineStart)))
            {
                return;
            }
            @out.append(10);
            origins.append(null);
            atLineStart = true;
            pendingSpace = false;
            blankLines = 0;
        }

        public void blankLine()
        {
            if ((inline > 0))
            {
                pendingSpace = true;
                return;
            }
            newline();
            if (!((blankLines == 0) && (!@out.isEmpty)))
            {
                return;
            }
            @out.append(10);
            origins.append(null);
            blankLines = 1;
        }

        public void space()
        {
            if ((!atLineStart))
            {
                pendingSpace = true;
            }
        }

        public FormattedSource finish()
        {
            var @out = @out;
            var origins = origins;
            while (((@out.last == 10) || (@out.last == 32)))
            {
                if ((@out.removeLast() == 10))
                {
                    origins.removeLast();
                }
            }
            return new FormattedSource(text: new String(decoding: @out, @as: UTF16.self), origins: origins);
        }
    }

    private record struct Context(Kind kind, long ternaries = 0, bool isSwitch = false, bool inCase = false, bool isDo = false, bool forHeader = false, ulong owner = 0, bool multiline = false)
    {
        public enum Kind
        {
            brace,
            paren,
            bracket,
            template,
        }
    }

    private enum Role
    {
        start,
        open,
        dot,
        prefix,
        word,
        binary,
    }

    private static readonly HashSet<string> voidElements = new[] { "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr", "keygen", "command" };

    private static readonly HashSet<string> closedBySibling = new[] { "p", "li", "option", "tr", "td", "th", "dt", "dd" };

    private static readonly HashSet<string> preserved = new[] { "pre", "textarea" };

    private static long firstSignificant(UnsafeBufferPointer<ushort> u, long start, long end)
    {
        var k = start;
        while ((k < end) && (SourceLexing.isSpace(u[k]) || SourceLexing.isNewline(u[k])))
        {
            k += 1;
        }
        return k;
    }
}
