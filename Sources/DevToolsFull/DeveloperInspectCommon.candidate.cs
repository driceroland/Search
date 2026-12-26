// Generated from Sources/DevToolsFull/DeveloperInspectCommon.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperProblemNote(string text) : View
{
    public string text { get; init; } = text;
}
