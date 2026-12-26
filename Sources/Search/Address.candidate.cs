// Generated from Sources/Search/Address.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Address
{
    private static readonly HashSet<string> ours = new[] { "http", "https", "file", "about", "data", InternalPage.scheme };

    public static bool lanName(string host)
    {
        return new[] { "local", "lan", "home", "home.arpa", "localdomain", "internal" }.contains((__swiftArg2_0) => ((host == __swiftArg2_0) || host.hasSuffix(("." + __swiftArg2_0))));
    }
}
