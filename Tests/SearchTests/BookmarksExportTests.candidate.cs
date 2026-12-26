// Generated from Tests/SearchTests/BookmarksExportTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BookmarksExportTests
{
    private Bookmark site(string title, string url)
    {
        return new Bookmark(title: title, url: url, children: null);
    }

    private record struct Shape
    {
        public readonly string title;

        public readonly string? url;

        public readonly List<Shape>? children;

        public Shape(Bookmark node)
        {
            title = node.title;
            url = node.url;
            children = node.children?.map(Shape.init);
        }
    }

    [global::Xunit.Fact]
    public void testTheFileIsNamedForItsProfileOnlyWhenThereAreSeveral()
    {
        var work = new Profile(id: Guid.NewGuid(), name: "Work", home: Guid.NewGuid());
        ((Action)(() => { var __swiftActual1 = Browser.bookmarksFileName(work, several: false); var __swiftExpected1 = "Search Bookmarks.html"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Browser.bookmarksFileName(work, several: true); var __swiftExpected2 = "Search Bookmarks (Work).html"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testTheConfirmationSaysSyncAndWhatWontCome()
    {
        var none = Browser.replacingDetail(dropped: 0);
        global::Xunit.Assert.True(none.contains("With sync on, your other devices get the change too."));
        global::Xunit.Assert.False(none.contains("won't come in"));
        global::Xunit.Assert.True(Browser.replacingDetail(dropped: 1).contains("1 link in the file isn't a web address"));
        global::Xunit.Assert.True(Browser.replacingDetail(dropped: 3).contains("3 links in the file aren't web addresses"));
    }
}
