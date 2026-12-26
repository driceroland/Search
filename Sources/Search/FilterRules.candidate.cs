// Generated from Sources/Search/FilterRules.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class FilterRules
{
    private static readonly long chunkLimit = 150_000;

    private static readonly long maxChunks = 8;

    private static readonly long selectorsPerRule = 1_000;

    private enum Kind : long
    {
        generic,
        genericException,
        site,
        cosmeticException,
        block,
        exception,
    }

    private static bool isUnsupportedCosmetic(string line)
    {
        return ((((((line.contains("#@#") || line.contains("#?#")) || line.contains("#$#")) || line.contains("#%#")) || line.contains("#@?#")) || line.contains("#@$#")) || line.contains("#@%#"));
    }

    private static bool supportedSelector(string selector)
    {
        var unsupported = new[] { ":has-text(", ":contains(", ":matches-", ":upward(", ":xpath(", ":min-text-length(", ":watch-attr(", ":remove(", ":style(", ":nth-ancestor(", ":contains-", ":-abp-" };
        return ((((!selector.isEmpty) && (!selector.hasPrefix)("+js")) && (!selector.hasPrefix)("^")) && (!unsupported.contains)(where: selector.lowercased().contains));
    }

    public static bool validDomain(Substring host)
    {
        return (((((!host.isEmpty) && (!host.hasPrefix)(".")) && (!host.hasSuffix)(".")) && (!host.contains)("..")) && host.allSatisfy)((__swiftArg1_0) => (__swiftArg1_0.isASCII && (((__swiftArg1_0.isLetter || __swiftArg1_0.isNumber) || ".-_".contains(__swiftArg1_0)))));
    }
}
