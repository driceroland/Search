using System.Globalization;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HomeTilesTests
{
    [Theory]
    [InlineData("javascript:alert(1)", TileProblem.Scheme)]
    [InlineData("data:text/html,x", TileProblem.Scheme)]
    [InlineData("file:///C:/test", TileProblem.Scheme)]
    [InlineData("about:blank", TileProblem.Scheme)]
    [InlineData("chrome-extension://abc/popup", TileProblem.Scheme)]
    [InlineData("mailto:someone@example.com", TileProblem.Scheme)]
    [InlineData("   ", TileProblem.Empty)]
    [InlineData("hello world", TileProblem.NotAddress)]
    [InlineData("todo", TileProblem.NotAddress)]
    [InlineData("someone@example.com", TileProblem.NotAddress)]
    [InlineData("https://bank.example@evil.example/", TileProblem.Credentials)]
    [InlineData("https://user:pass@example.com/", TileProblem.Credentials)]
    public void UnsafeOrInvalidAddressesAreRefused(string input, TileProblem problem) =>
        Assert.Equal(problem, TileAddress.Read(input, out _));

    [Theory]
    [InlineData("example.com", "https://example.com/", "example.com")]
    [InlineData("  https://www.Example.com/a?b=1#c  ", "https://www.example.com/a?b=1#c", "example.com")]
    [InlineData("localhost:3000", "http://localhost:3000/", "localhost:3000")]
    [InlineData("192.168.1.10/admin", "http://192.168.1.10/admin", "192.168.1.10")]
    [InlineData("https://example.com:443/", "https://example.com/", "example.com")]
    [InlineData("аррӏе.com", "https://xn--80ak6aa92e.com/", "xn--80ak6aa92e.com")]
    public void WebAddressesFollowTheAddressField(string input, string expected, string label)
    {
        Assert.Null(TileAddress.Read(input, out var url));
        Assert.Equal(expected, url.AbsoluteUri);
        Assert.Equal(label, TileAddress.Shown(url));
    }

    [Fact]
    public void LengthLimitAppliesToTheEncodedAddress()
    {
        Assert.Equal(TileProblem.TooLong, TileAddress.Read("https://example.com/" + new string('a', 2048), out _));
        Assert.Equal(TileProblem.TooLong, TileAddress.Read("https://example.com/" + new string('é', 500), out _));
        Assert.Null(TileAddress.Read("https://example.com/" + new string('a', 2008), out _));
    }

    [Fact]
    public void NamesStayPlainShortAndOnOneLine()
    {
        Assert.Equal("Two lines and more", TileName.Clean("  Two\nlines\r\n\tand\0more  "));
        Assert.Equal("<img src=x>", TileName.Clean("<img src=x>"));
        Assert.Equal("abc", TileName.Clean("\u202ea\u2066b\u200fc"));
        var repeated = string.Concat(Enumerable.Repeat("👩‍👩‍👧", 80));
        Assert.Equal(60, new StringInfo(TileName.Clean(repeated)).LengthInTextElements);
    }

    [Theory]
    [InlineData("… lower", "L")]
    [InlineData("- e\u0301cole", "E\u0301")]
    [InlineData("𐐷 site", "𐐏")]
    [InlineData("² site", "²")]
    [InlineData("…", "·")]
    public void FallbackMarkUsesTheFirstLetterOrNumber(string label, string mark) =>
        Assert.Equal(mark, HomeTiles.Letter(label));

    [Fact]
    public void TilePrefersThePinnedHomeOverItsCurrentPage()
    {
        const string address = "https://example.com/page";
        var loose = new Tab { Url = address };
        var current = new Tab { Pinned = true, Url = address };
        var home = new Tab { Pinned = true, PinHome = address + "/", Url = "https://else.example/" };
        var hidden = new Tab { Pinned = true, PutDown = true, PinHome = address };
        var privatePin = new Tab { Pinned = true, Private = true, PinHome = address };
        var destination = new Uri(address);
        Assert.Same(home, HomeTiles.MatchingPin(destination, [loose, hidden, privatePin, current, home]));
        Assert.Same(current, HomeTiles.MatchingPin(destination, [loose, hidden, privatePin, current]));
        Assert.Null(HomeTiles.MatchingPin(destination, [loose, hidden, privatePin]));
    }

    [Fact]
    public void HomeBelongsToTheCurrentProfileAndSurvivesSaving()
    {
        var library = new Library { Bookmarks = [new Bookmark("Other", "https://news.example/")] };
        Assert.Null(library.SaveTile(" News\n", "news.example"));
        Assert.Null(library.SaveTile("", "https://www.mail.example/"));
        var restored = JsonSerializer.Deserialize<Library>(JsonSerializer.Serialize(library))!;
        Assert.Equal(["News", "mail.example"], restored.Tiles().Select(tile => tile.Title));
        Assert.Equal("Other", restored.Bookmarks[0].Title);
        Assert.Empty(new Library().Tiles());
    }

    [Fact]
    public void BadEntriesAndNestedSitesAreIgnored()
    {
        var library = new Library { Bookmarks = [
            new("Script", "javascript:void(0)", "home"), new("File", "file:///x", "home"),
            new("Trick", "https://a@evil.example/", "home"), new("Broken", "bad", "home"),
            new("Deep", "https://deep.example/", "home / Sub"), new("Good", "https://good.example/", "home")
        ] };
        Assert.Equal("Good", Assert.Single(library.Tiles()).Title);
        Assert.False(library.RemoveTile(library.Bookmarks[1]));
        Assert.False(library.MoveTile(library.Bookmarks[2], 0));
    }

    [Fact]
    public void TwelveAtMostAndNoDuplicates()
    {
        var library = new Library();
        for (var index = 0; index < 12; index++) Assert.Null(library.SaveTile("", $"s{index}.example"));
        Assert.Equal(TileProblem.Full, library.SaveTile("more", "more.example"));
        Assert.False(library.CanAddTile("more.example"));
        Assert.True(library.RemoveTile(library.Tiles()[0]));
        Assert.Equal(TileProblem.Already, library.SaveTile("Twin", "s1.example"));
        Assert.False(library.CanAddTile("s1.example"));
        Assert.True(library.CanAddTile("more.example"));
    }

    [Fact]
    public void RenameKeepsTheExactAddressAndRefusalChangesNothing()
    {
        var library = new Library { Bookmarks = [new("Old", "https://a.example", "Home")] };
        Assert.Null(library.SaveTile("B", "b.example"));
        var a = library.Tiles()[0];
        Assert.Equal(TileProblem.Already, library.SaveTile("Alpha", "b.example", a));
        Assert.Equal(TileProblem.Scheme, library.SaveTile("Alpha", "javascript:void(0)", a));
        Assert.Same(a, library.Tiles()[0]);
        Assert.Null(library.SaveTile("  Alpha\u202e ", Address.Editable(new Uri(a.Url)), a));
        Assert.Equal("Alpha", library.Tiles()[0].Title);
        Assert.Equal(a.Url, library.Tiles()[0].Url);
        Assert.Equal(TileProblem.NotAddress, library.SaveTile("Stale", "a.example", a));
    }

    [Fact]
    public void MovingTilesLeavesOtherFolderContentsIntact()
    {
        var library = new Library { Bookmarks = [
            new("A", "https://a.example/", "Home"), new("Hidden", "https://nested.example/", "Home / Sub"),
            new("B", "https://b.example/", "Home"), new("File", "file:///x", "Home"),
            new("C", "https://c.example/", "Home"), new("D", "https://d.example/", "Home")
        ] };
        string Names() => string.Concat(library.Tiles().Select(site => site.Title));
        Assert.True(library.MoveTile(library.Tiles()[0], 99));
        Assert.Equal("BCDA", Names());
        Assert.True(library.MoveTile(library.Tiles()[3], -4));
        Assert.Equal("ABCD", Names());
        Assert.True(library.MoveTile(library.Tiles()[1], 2));
        Assert.Equal("ACBD", Names());
        Assert.Contains("Home / Sub", library.BookmarkFolderPaths());
        Assert.Contains(library.Bookmarks, site => site.Title == "File");
    }

    [Fact]
    public void PrivateTabsCanSeeTilesButCannotEdit()
    {
        var prefs = new Preferences();
        Assert.False(HomeTiles.Editable(prefs, false));
        prefs.HomeTiles = true;
        Assert.False(HomeTiles.Editable(prefs, true));
        Assert.True(HomeTiles.Editable(prefs, false));
        Assert.True(HomeTiles.Showing(true, true, false, false, ""));
        Assert.True(HomeTiles.Showing(true, false, true, false, ""));
        Assert.False(HomeTiles.Showing(true, false, true, true, ""));
        Assert.False(HomeTiles.Showing(true, true, false, false, "typing"));
    }

    [Fact]
    public void SavedIconsBelongOnlyToExactRegularHomeSites()
    {
        var library = new Library();
        var page = new Uri("https://a.example/one");
        var other = new Uri("https://a.example/two");
        var pixels = new byte[Library.TileIconBytes];
        pixels[0] = 123;
        Assert.False(library.RememberTileIcon(page, pixels, false));
        Assert.Null(library.SaveTile("One", page.AbsoluteUri));
        Assert.False(library.RememberTileIcon(page, pixels, true));
        Assert.False(library.RememberTileIcon(other, pixels, false));
        Assert.False(library.RememberTileIcon(page, pixels.AsSpan(1), false));
        Assert.True(library.RememberTileIcon(page, pixels, false));
        pixels[0] = 32;
        var restored = JsonSerializer.Deserialize<Library>(JsonSerializer.Serialize(library))!;
        Assert.Equal(123, restored.TileIcon(page)![0]);
        Assert.Null(restored.TileIcon(other));
        Assert.Null(restored.SaveTile("Rename", page.AbsoluteUri, restored.Tiles()[0]));
        Assert.NotNull(restored.TileIcon(page));
        Assert.Null(restored.SaveTile("Two", other.AbsoluteUri, restored.Tiles()[0]));
        Assert.Null(restored.TileIcon(page));
        Assert.Null(restored.HomeTileIcons);
        Assert.True(restored.RememberTileIcon(other, pixels, false));
        Assert.True(restored.RemoveTile(restored.Tiles()[0]));
        Assert.Null(restored.HomeTileIcons);
    }

    [Fact]
    public void CacheSizeAndImportedIconDataAreBounded()
    {
        var library = new Library();
        var pixels = new byte[Library.TileIconBytes];
        for (var index = 0; index < 12; ++index)
        {
            var url = new Uri($"https://s{index}.example/");
            Assert.Null(library.SaveTile("", url.AbsoluteUri));
            Assert.True(library.RememberTileIcon(url, pixels, false));
        }
        Assert.Equal(12, library.HomeTileIcons!.Count);
        Assert.Equal(48 * 1024, library.HomeTileIcons.Values.Sum(item => Convert.FromBase64String(item).Length));
        var first = library.Tiles()[0];
        Assert.True(library.MoveBookmark(first, ""));
        Assert.Equal(11, library.HomeTileIcons.Count);
        library.HomeTileIcons = new()
        {
            ["https://unrelated.example/"] = Convert.ToBase64String(pixels),
            [library.Tiles()[0].Url] = new string('?', 5464),
            [library.Tiles()[1].Url] = Convert.ToBase64String(new byte[Library.TileIconBytes + 1])
        };
        Assert.Null(library.HomeTileIcons);
    }

    [Fact]
    public void HeightFollowsRowsAndWidth()
    {
        Assert.Equal(0, HomeTiles.Height([], 44));
        Assert.Equal(28, HomeTiles.Height([60, 60], 126));
        Assert.Equal(62, HomeTiles.Height([60, 60], 125));
        Assert.Equal(96, HomeTiles.Height([60, 60, 60], 20));
        Assert.Equal([new HomeTiles.Row(0, 2, 126), new HomeTiles.Row(2, 1, 53)],
            HomeTiles.Rows([60, 60, 53], 126));
    }
}
