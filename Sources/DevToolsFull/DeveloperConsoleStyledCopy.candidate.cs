// Generated from Sources/DevToolsFull/DeveloperConsoleStyledCopy.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class ConsoleStyledCopy
{
    public static readonly double fontSize = 11;

    public static NSColor nsColor(ConsoleColor color)
    {
        return new NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha);
    }
}
