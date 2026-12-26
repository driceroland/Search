// Generated from Tests/SearchTests/BookmarkMenuEverywhereTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BookmarkMenuEverywhereTests
{
    [global::Xunit.Fact]
    public void testMoveToOffersTheTopLevelOnlyInAFolder()
    {
        var inside = new Bookmark(title: "Inside", url: "https://example.com/a", children: null);
        var top = new Bookmark(title: "Top", url: "https://example.com/b", children: null);
        var folder = Bookmark.folder("Reading", new[] { inside });
        var roots = new[] { folder, top };
        global::Xunit.Assert.True(BookmarkActions.inFolder(inside, roots));
        global::Xunit.Assert.False(BookmarkActions.inFolder(top, roots));
        global::Xunit.Assert.False(BookmarkActions.inFolder(folder, roots));
    }
}
