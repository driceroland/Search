using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BookmarksVisualsTests
{
    [Fact]
    public void MoveTargetsUseTheDisplayNameAndSkipTheSelectedFolderAndItsDescendants()
    {
        var library = new Library();
        var first = library.AddBookmarkFolder("Reading")!;
        var second = library.AddBookmarkFolder("Reading")!;
        var child = library.AddBookmarkFolder("Inside", first)!;
        var nested = library.AddBookmarkFolder("Inside", second)!;
        var site = library.AddBookmark("Sample", "http://127.0.0.1/bookmark-fixture", child)!;
        var roots = library.BookmarkTree();

        Assert.Equal(new[] { (second, "Reading", 0), (nested, "Inside", 1) },
            library.BookmarkDestinations(roots[0]));
        Assert.Equal(new[] { (first, "Reading", 0), (second, "Reading", 0), (nested, "Inside", 1) },
            library.BookmarkDestinations(roots[0].Descendants().Single(node => ReferenceEquals(node.Site, site))));
    }

    [Fact]
    public void MoveTargetsLeaveRoomForTheWholeFolderTree()
    {
        var library = new Library();
        var top = library.AddBookmarkFolder("Moving")!;
        library.AddBookmarkFolder("Child", top);
        var path = new string[64];
        var parent = "";
        for (var index = 0; index < path.Length; index++)
            parent = path[index] = library.AddBookmarkFolder("Level " + index, parent)!;
        var destinations = library.BookmarkDestinations(library.BookmarkTree()[0]).ToArray();
        Assert.Contains((path[61], "Level 61", 61), destinations);
        Assert.DoesNotContain(destinations, target => target.Path == path[62] || target.Path == path[63]);
    }
}
