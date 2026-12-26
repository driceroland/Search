// Generated from Sources/Search/MessageCodeTarget.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct MessageCodeTarget
{
    public readonly Guid tab;

    public readonly ulong document;

    public readonly Uri page;

    public readonly string field;
}
