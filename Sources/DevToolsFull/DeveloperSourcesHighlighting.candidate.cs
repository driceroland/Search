// Generated from Sources/DevToolsFull/DeveloperSourcesHighlighting.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct SourceToken(long start, long length, SourceTokenKind kind)
{
    public long end
    {
        get
        {
            return (start + length);
        }
    }
}

internal static class SourceTheme
{
    private static NSColor rgb(long r, long g, long b)
    {
        return new NSColor(srgbRed: (checked((double)(r)) / 255), green: (checked((double)(g)) / 255), blue: (checked((double)(b)) / 255), alpha: 1);
    }
}

internal static class SourceLexing
{
    public static bool isNewline(ushort c)
    {
        return ((((c == 10) || (c == 13)) || (c == 0x2028)) || (c == 0x2029));
    }

    public static bool isSpace(ushort c)
    {
        return (((((((((((c == 32) || (c == 9)) || (c == 11)) || (c == 12)) || (c == 0xA0)) || (c == 0xFEFF)) || (((c >= 0x2000) && (c <= 0x200A)))) || (c == 0x202F)) || (c == 0x205F)) || (c == 0x3000)) || (c == 0x1680));
    }

    public static bool isDigit(ushort c)
    {
        return ((c >= 48) && (c <= 57));
    }

    public static bool isIDStart(ushort c)
    {
        return (((((((c >= 97) && (c <= 122))) || (((c >= 65) && (c <= 90)))) || (c == 36)) || (c == 95)) || ((((c >= 0x80) && (!isSpace)(c)) && (!isNewline)(c))));
    }

    public static bool isIDPart(ushort c)
    {
        return (isIDStart(c) || isDigit(c));
    }

    public static List<long> lineStarts(string text)
    {
        var starts = new[] { 0 };
        ushort previous = 0;
        long index = 0;
        foreach (var c in text.utf16)
        {
            if ((c == 10))
            {
                if ((previous == 13))
                {
                    starts[(starts.count - 1)] = (index + 1);
                }
                else
                {
                    starts.append((index + 1));
                }
            }
            else
            {
                if (((((c == 13) || (c == 0x2028)) || (c == 0x2029)) || (c == 0x85)))
                {
                    starts.append((index + 1));
                }
            }
            previous = c;
            index += 1;
        }
        return starts;
    }

    public static bool looksMinified(string text)
    {
        long length = 0;
        long @long = 0;
        long lines = 0;
        foreach (var c in text.utf16)
        {
            if (((c == 10) || (c == 13)))
            {
                if ((length > 0))
                {
                    lines += 1;
                }
                if ((length > 500))
                {
                    @long += 1;
                }
                length = 0;
            }
            else
            {
                length += 1;
            }
        }
        if ((length > 0))
        {
            lines += 1;
        }
        if ((length > 500))
        {
            @long += 1;
        }
        return ((@long > 0) && (((lines < 10) || ((@long * 20) >= lines))));
    }
}

internal record struct JSLexeme(Kind kind, long start, long end, byte breaks)
{
}

internal record struct JSKeyword(ushort rawValue) : OptionSet
{
    public ushort rawValue { get; init; } = rawValue;
}

internal struct JSLexer
{
    public readonly UnsafeBufferPointer<ushort> u;

    public readonly long end;

    public readonly bool jsx;

    public long i;

    public List<JSLexeme> @out = new List<JSLexeme> {  };

    private enum Brace
    {
        block,
        template,
        jsxAttribute,
        jsxChild,
    }

    private enum Mode
    {
        js,
        jsxAttributes,
        jsxChildren,
    }

    private List<Brace> braces = new List<Brace> {  };

    private List<long> jsxDepths = new List<long> {  };

    private byte breaks = 0;

    private JSLexeme? last;

    public JSLexer(UnsafeBufferPointer<ushort> u, long start = 0, long? end = null, bool jsx = false)
    {
        this.u = u;
        this.i = start;
        this.end = (end ?? u.count);
        this.jsx = jsx;
        @out.reserveCapacity((((this.end - start)) / 4));
    }

    public static List<JSLexeme> lex(UnsafeBufferPointer<ushort> u, long start = 0, long? end = null, bool jsx = false)
    {
        var lexer = new JSLexer(u, start: start, end: end, jsx: jsx);
        lexer.run();
        return lexer.@out;
    }

    private ushort at(long k)
    {
        return ((k < end) ? u[k] : 0);
    }

    private void emit(JSLexeme.Kind kind, long start, long stop)
    {
        var lexeme = new JSLexeme(kind: kind, start: start, end: stop, breaks: breaks);
        @out.append(lexeme);
        breaks = 0;
        if ((!lexeme.isComment))
        {
            last = lexeme;
        }
    }

    private long? regexEnd(long from)
    {
        var j = (from + 1);
        bool inClass = false;
        while ((j < end))
        {
            var d = u[j];
            if (SourceLexing.isNewline(d))
            {
                return null;
            }
            if ((d == new UInt16(ascii: "\\")))
            {
                j += 2;
                continue;
            }
            if ((d == new UInt16(ascii: "[")))
            {
                inClass = true;
            }
            else
            {
                if ((d == new UInt16(ascii: "]")))
                {
                    inClass = false;
                }
                else
                {
                    if (((d == new UInt16(ascii: "/")) && (!inClass)))
                    {
                        j += 1;
                        while ((j < end) && SourceLexing.isIDPart(u[j]))
                        {
                            j += 1;
                        }
                        return j;
                    }
                }
            }
            j += 1;
        }
        return null;
    }

    private void scanName()
    {
        while ((i < end) && (((SourceLexing.isIDPart(u[i]) || (u[i] == new UInt16(ascii: "-"))) || (u[i] == new UInt16(ascii: "."))) || (u[i] == new UInt16(ascii: ":"))))
        {
            i += 1;
        }
    }
}

internal static class SourceHighlighter
{
    public static long cssStringEnd(UnsafeBufferPointer<ushort> u, long k, long end)
    {
        var quote = u[k];
        var j = (k + 1);
        while ((j < end))
        {
            var c = u[j];
            if ((c == new UInt16(ascii: "\\")))
            {
                j += 2;
                continue;
            }
            if ((c == quote))
            {
                return (j + 1);
            }
            if ((c == 10))
            {
                return j;
            }
            j += 1;
        }
        return end;
    }

    private static bool isCSSName(ushort c)
    {
        return ((SourceLexing.isIDPart(c) || (c == new UInt16(ascii: "-"))) || (c == new UInt16(ascii: "\\")));
    }
}

internal enum HTMLScriptKind
{
    javascript,
    json,
}
