// Generated from Tests/SearchTests/BookmarksAfterHistoryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BookmarksAfterHistoryTests
{
    [global::Xunit.Fact]
    public void testIsOffByDefaultAndFindable()
    {
        var saved = Store.settings.@object(forKey: "field.bookmarksAfter");
        try
        {
            Store.settings.removeObject(forKey: "field.bookmarksAfter");
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.bookmarksAfterHistory);
            global::Xunit.Assert.True(SettingsIndex.find("bookmarks after").contains((__swiftArg1_0) => (__swiftArg1_0.id == "field.bookmarksAfter")));
            global::Xunit.Assert.True(SettingsIndex.apply("field.bookmarksAfter", true, to: prefs));
            global::Xunit.Assert.True(prefs.bookmarksAfterHistory);
            global::Xunit.Assert.True(new Preferences().bookmarksAfterHistory);
        }
        finally
        {
            Store.settings.set(saved, forKey: "field.bookmarksAfter");
        }
    }
}
