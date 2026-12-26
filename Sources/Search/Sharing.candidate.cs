// Generated from Sources/Search/Sharing.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public static Action<List<Uri>, NSRect, NSView, NSRectEdge>? presentShare;

    public void share(List<Tab> tabs, bool atPointer = false)
    {
        var urls = tabs.compactMap((__swiftArg1_0) => (__swiftArg1_0.isWeb ? __swiftArg1_0.address : null));
        if (!((!urls.isEmpty)))
        {
            return;
        }
        shareURLs(urls, page: null, atPointer: atPointer);
    }
}
