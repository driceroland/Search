// Generated from Sources/Search/Substitutions.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum Substitution
{
    quotes,
    dashes,
    replacement,
}

internal static class SubstitutionRawValues
{
    public static string RawValue(Substitution value) => value switch
    {
        Substitution.quotes => "quotes",
        Substitution.dashes => "dashes",
        Substitution.replacement => "replacement",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}
