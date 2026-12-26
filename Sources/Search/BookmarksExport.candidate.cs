// Generated from Sources/Search/BookmarksExport.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public static string bookmarksFileName(Profile profile, bool several)
    {
        return (several ? $"Search Bookmarks ({(profile.name)}).html" : "Search Bookmarks.html");
    }
}
