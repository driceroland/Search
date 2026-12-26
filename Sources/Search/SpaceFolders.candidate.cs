// Generated from Sources/Search/SpaceFolders.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public bool convertsFolders
    {
        get
        {
            return (prefs.usesSpaces && regularWindow);
        }
    }
}
