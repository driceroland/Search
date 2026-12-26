// Generated from Tests/SearchTests/PinLinkWayTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinLinkWayTests
{
    private Browser.PinWay way(Uri url, Uri? from, bool newWindow, bool peek = true, bool tab)
    {
        return Browser.pinWay(url, from: from, newWindow: newWindow, pinsPeek: peek, linksNewTab: tab);
    }
}
