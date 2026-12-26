// Generated from Tests/SearchTests/ExtensionsAtAddressTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionsAtAddressTests
{
    private long columns(long count, double width)
    {
        return ExtensionsAtAddress.cells(count, width: width).filter((__swiftArg2_0) => (__swiftArg2_0.minY == 0)).count;
    }
}

public sealed class ExtensionsAtAddressShownTests
{
    private List<(string, Any?)> saved = new List<(string, Any?)> {  };
}
