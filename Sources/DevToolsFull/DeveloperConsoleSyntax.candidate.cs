// Generated from Sources/DevToolsFull/DeveloperConsoleSyntax.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperConsoleSyntax
{
    public record struct Prepared(string expression, bool awaited = false);

    private static readonly JSContext? context = new JSContext();
}
