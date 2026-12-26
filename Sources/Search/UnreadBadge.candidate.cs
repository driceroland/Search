// Generated from Sources/Search/UnreadBadge.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct UnreadBadge(string count, double icon = 16, Color? ring = null) : View
{
    public string count { get; init; } = count;
}

partial class Tab
{
    public string? unread
    {
        get
        {
            return (asleep ? null : Unread.count(@in: title));
        }
    }
}
