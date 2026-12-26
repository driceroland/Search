// Generated from Sources/DevToolsFull/DeveloperSourcesEditing.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class SourceEditing
{
    public record struct Edit(NSRange range, string replacement, NSRange selection);

    private static readonly Dictionary<unichar, unichar> pairs = new Dictionary<unichar, unichar> { [40] = 41, [91] = 93, [123] = 125 };
}
