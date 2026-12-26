// Generated from Tests/SearchTests/ScrollbarsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ScrollbarsTests
{
    [global::Xunit.Fact]
    public void testChangeIsAnnounced()
    {
        var saved = Scrollbars.fade;
        try
        {
            Scrollbars.fade = false;
            var heard = expectation(forNotification: NSScroller.preferredScrollerStyleDidChangeNotification, @object: null);
            Scrollbars.fade = true;
            wait(@for: new[] { heard }, timeout: 1);
        }
        finally
        {
            Scrollbars.fade = saved;
        }
    }
}
