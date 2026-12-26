// Generated from Tests/SearchTests/ExtensionUpdateTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

private sealed class UpdateResponse
{
    private List<URLProtocol> requests = new List<URLProtocol> {  };

    private XCTestExpectation? nextStart;

    public long count
    {
        get
        {
            return @lock.withLock(() => requests.count);
        }
    }
}

private sealed class UpdateProtocol : URLProtocol
{
    public static UpdateResponse? response;
}
