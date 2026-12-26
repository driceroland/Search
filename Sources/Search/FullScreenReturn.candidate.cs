// Generated from Sources/Search/FullScreenReturn.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class FullScreenReturn
{
    private static List<NSObjectProtocol> watches = new List<NSObjectProtocol> {  };

    private static TimeInterval lastBounce = (-TimeInterval.infinity);

    public static readonly TimeInterval gap = 0.3;

    public static NSWindow? landing(NSWindow? front, NSWindow? key, bool clicked, bool keepsWindow, bool fullScreenInWindow = false, TimeInterval sinceLast, Func<NSWindow, bool> fills)
    {
        if (!((!keepsWindow) && (!fullScreenInWindow) && (sinceLast >= gap)))
        {
            return null;
        }
        return returning(left: front, key: key, clicked: clicked, fills: fills);
    }

    public static void leaving(NSWindow? key)
    {
        left = key.flatMap((__swiftArg2_0) => (holdsFullScreenPage(__swiftArg2_0) ? __swiftArg2_0 : null));
    }
}
