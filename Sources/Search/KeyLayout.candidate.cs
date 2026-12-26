// Generated from Sources/Search/KeyLayout.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class KeyLayout
{
    public struct Layout
    {
        public readonly Data data;

        public readonly bool isLatin;

        public Layout(Data data, bool isLatin)
        {
            this.data = data;
            this.isLatin = isLatin;
        }
    }

    private static Layout? pairedLatin()
    {
        return new TISCopyCurrentASCIICapableKeyboardLayoutInputSource().flatMap((__swiftArg3_0) => new Layout(__swiftArg3_0.takeRetainedValue()));
    }
}
