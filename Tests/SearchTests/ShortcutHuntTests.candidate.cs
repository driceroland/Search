// Generated from Tests/SearchTests/ShortcutHuntTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ShortcutHuntTests
{
    private Command command(string id)
    {
        return (Command.all.first((__swiftArg1_0) => (__swiftArg1_0.id == id)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
    }

    [global::Xunit.Fact]
    public void testBookmarkFindsAddThisPage()
    {
        var add = command("bookmarks.add");
        global::Xunit.Assert.True(add.found(by: "bookm", key: add.defaultKey));
        global::Xunit.Assert.True(add.found(by: "Bookmark", key: add.defaultKey));
    }

    [global::Xunit.Fact]
    public void testNameAndKeyStillFind()
    {
        var add = command("bookmarks.add");
        global::Xunit.Assert.True(add.found(by: "add this", key: add.defaultKey));
        global::Xunit.Assert.True(add.found(by: "⇧⌘B", key: add.defaultKey));
        global::Xunit.Assert.True(add.found(by: "", key: null));
        global::Xunit.Assert.False(add.found(by: "reload", key: add.defaultKey));
    }
}
