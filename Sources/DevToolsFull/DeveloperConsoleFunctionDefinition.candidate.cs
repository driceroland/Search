// Generated from Sources/DevToolsFull/DeveloperConsoleFunctionDefinition.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

partial class DeveloperToolsSession
{
    public record struct FunctionDefinition(string url, long line, long column)
    {
        public string url { get; init; } = url;
        public long line { get; init; } = line;
        public long column { get; init; } = column;
    }
}
