// Generated from scripts/mldsa.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.scripts;

internal static class mldsaFile
{
    public static Never fail(string message)
    {
        FileHandle.standardError.write(new Data($"mldsa: {(message)}\n".utf8));
        exit(1);
    }
}
