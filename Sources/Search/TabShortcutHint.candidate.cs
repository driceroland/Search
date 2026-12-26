// Generated from Sources/Search/TabShortcutHint.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

private struct TabShortcutNumbers : EnvironmentKey
{
    public static readonly Dictionary<Guid, long> defaultValue = new Dictionary<Guid, long> {  };
}

internal record struct TabShortcutNumber(long number, bool space = false) : View
{
    public long number { get; init; } = number;
}
