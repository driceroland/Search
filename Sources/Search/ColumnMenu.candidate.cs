// Generated from Sources/Search/ColumnMenu.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ColumnMenu
{
    public static NSPasteboard board = NSPasteboard.general;

    private sealed class Do : NSObject
    {
        public readonly Action run;

        public Do(Action run)
        {
            this.run = run;
        }

        public void go()
        {
            run();
        }
    }
}
